// This is a manually executed local asset import integration test.
// It organizes specified clips from recordings/ and generates App audio files
// which are ignored by Git. This test is not included in scripts/check.sh.

import test from 'node:test';
import assert from 'node:assert';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';

import { clipSpecs, probeAudio, resolvePaths, prepareClip, getHash } from './prepare-clips-202612.mjs';

const FFMPEG = '/opt/homebrew/bin/ffmpeg';

function calculateRMS(buffer) {
  let sum = 0;
  for (let i = 0; i < buffer.length; i += 2) {
    const sample = buffer.readInt16LE(i);
    sum += sample * sample;
  }
  return Math.sqrt(sum / (buffer.length / 2));
}

function getPCMRange(filePath, start, duration) {
  const result = spawnSync(FFMPEG, [
    '-loglevel', 'error',
    '-ss', start.toFixed(3),
    '-i', filePath,
    '-t', duration.toFixed(3),
    '-f', 's16le',
    '-acodec', 'pcm_s16le',
    '-ar', '48000',
    '-ac', '2',
    'pipe:1',
  ]);

  if (result.status !== 0) {
    throw new Error(`FFMPEG PCM extraction failed: ${result.stderr}`);
  }
  return result.stdout;
}

const targetDurations = {
  'B4-1-ending': 122.00,
  'MD-clip': 55.60,
  '1812-clip1': 88.00,
  'TRJ-clip1': 24.00,
};

for (const id of Object.keys(clipSpecs)) {
  test(`Import and verify clip: ${id}`, async () => {
    const spec = clipSpecs[id];
    const paths = resolvePaths(id);
    const { clipPath, unfinishedPath, outputSpath } = paths;

    if (id === 'TRJ-clip1' && fs.existsSync(clipPath)) {
      console.log(`[Note] ${id} was already cut in recordings/clips/`);
    }

    let hashBefore = null;
    let sourceType = 'unknown';

    // Determine source and record hash before processing
    if (fs.existsSync(clipPath)) {
      hashBefore = getHash(clipPath);
      sourceType = 'existing';
    } else if (fs.existsSync(unfinishedPath)) {
      hashBefore = getHash(unfinishedPath);
      sourceType = 'precut';
    } else if (id === 'TRJ-clip1') {
      const fullSourcePath = path.join(paths.unfinishedDir, spec.specialSource);
      if (fs.existsSync(fullSourcePath)) {
        hashBefore = getHash(fullSourcePath);
        sourceType = 'full';
      }
    }

    const result = await prepareClip(id);

    if (sourceType === 'existing' || sourceType === 'precut') {
      const hashAfter = getHash(clipPath);
      assert.strictEqual(hashAfter, hashBefore, `Source ${id}.m4a content changed!`);
    } else if (sourceType === 'full') {
      const fullSourcePath = path.join(paths.unfinishedDir, spec.specialSource);
      const hashAfter = getHash(fullSourcePath);
      assert.strictEqual(hashAfter, hashBefore, `Full recording ${spec.specialSource} was modified!`);
    }

    const probed = probeAudio(outputSpath);
    assert.strictEqual(probed.codec_name, 'aac', `Clip ${id} should be AAC`);
    assert.strictEqual(probed.sample_rate, 48000, `Clip ${id} should be 48000Hz`);
    assert.strictEqual(probed.channels, 2, `Clip ${id} should be 2 channels`);

    const target = targetDurations[id];
    assert.ok(Math.abs(probed.duration - target) < 0.08, `Clip ${id} duration ${probed.duration}s deviates from target ${target}s by more than 0.08s`);

    const outputDuration = probed.duration;
    const fadeStart = outputDuration - spec.fade;
    
    const last50msPCM = getPCMRange(outputSpath, outputDuration - 0.05, 0.05);
    const lastRMS = calculateRMS(last50msPCM);
    
    const preFadePCM = getPCMRange(outputSpath, fadeStart - 0.1, 0.1);
    const preFadeRMS = calculateRMS(preFadePCM);
    
    assert.ok(lastRMS < preFadeRMS, `Clip ${id} fade-out failed: last 50ms RMS (${lastRMS}) is not lower than pre-fade RMS (${preFadeRMS})`);

    console.log(`[${id}] Original: ${result.originalLength.toFixed(3)}s, Range: ${spec.start}-${spec.end}, Fade: ${spec.fade}s, Output: ${result.outputLength.toFixed(3)}s`);
  });
}
