import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';

const FFPROBE = '/opt/homebrew/bin/ffprobe';
const FFMPEG = '/opt/homebrew/bin/ffmpeg';

export const clipSpecs = {
  'B4-1-ending': {
    sourceLength: 126.450,
    start: 0.00,
    end: 122.00,
    fade: 0.75,
  },
  'MD-clip': {
    sourceLength: 61.688,
    start: 0.00,
    end: 55.60,
    fade: 0.65,
  },
  '1812-clip1': {
    sourceLength: 93.348,
    start: 3.60,
    end: 91.60,
    fade: 0.70,
  },
  'TRJ-clip1': {
    sourceLength: 24.00,
    start: 0.00,
    end: 24.00,
    fade: 0.65,
    specialSource: 'TRJ.m4a',
    specialRange: [365.00, 389.00],
  },
};

export function probeAudio(filePath) {
  const result = spawnSync(FFPROBE, [
    '-v', 'error',
    '-show_entries', 'format=duration:stream=codec_name,sample_rate,channels',
    '-of', 'json',
    filePath,
  ]);

  if (result.status !== 0) {
    throw new Error(`ffprobe failed: ${result.stderr}`);
  }

  const data = JSON.parse(result.stdout);
  const format = data.format;
  const stream = data.streams[0];

  return {
    duration: parseFloat(format.duration),
    codec_name: stream.codec_name,
    sample_rate: parseInt(stream.sample_rate, 10),
    channels: parseInt(stream.channels, 10),
  };
}

function getHash(filePath) {
  const buffer = fs.readFileSync(filePath);
  return crypto.createHash('sha256').update(buffer).digest('hex');
}

export function checkGitignore(id) {
  const { clipPath, unfinishedPath, outputSpath } = resolvePaths(id);
  const pathsToCheck = [clipPath, unfinishedPath, outputSpath];

  for (const p of pathsToCheck) {
    const result = spawnSync('git', ['check-ignore', '-q', '--', p]);
    if (result.status !== 0) {
      throw new Error(`Path ${p} is not ignored by Git (exit code ${result.status})`);
    }
  }
}

export function resolvePaths(id) {
  const clipsDir = path.join(process.cwd(), 'recordings/clips');
  const unfinishedDir = path.join(process.cwd(), 'recordings/unfinished');
  return {
    clipPath: path.join(clipsDir, `${id}.m4a`),
    unfinishedPath: path.join(unfinishedDir, `${id}.m4a`),
    outputSpath: path.join(process.cwd(), `patina/Clips/${id}.m4a`),
  };
}

export async function prepareClip(id) {
  const spec = clipSpecs[id];
  if (!spec) {
    throw new Error(`Unknown clip ID: ${id}`);
  }

  checkGitignore(id);

  const { clipPath, unfinishedPath, outputSpath } = resolvePaths(id);

  let sourcePath = '';

  if (id === 'TRJ-clip1') {
    if (fs.existsSync(clipPath)) {
      sourcePath = clipPath;
    } else {
      const fullSourcePath = path.join(unfinishedDir, spec.specialSource);
      if (!fs.existsSync(fullSourcePath)) {
        throw new Error(`Source ${spec.specialSource} not found in unfinished/`);
      }

      // Extract TRJ-clip1 from TRJ.m4a
      const [start, end] = spec.specialRange;
      const duration = end - start;

      // Try stream copy first
      const copyResult = spawnSync(FFMPEG, [
        '-loglevel', 'error',
        '-ss', start.toFixed(3),
        '-i', fullSourcePath,
        '-t', duration.toFixed(3),
        '-c', 'copy',
        '-avoid_negative_ts', 'make_zero',
        clipPath,
      ]);

      if (copyResult.status !== 0) {
        throw new Error(`FFMPEG copy failed: ${copyResult.stderr}`);
      }

      const probed = probeAudio(clipPath);
      if (Math.abs(probed.duration - duration) > 0.03) {
        // Precise decode
        spawnSync(FFMPEG, [
          '-loglevel', 'error',
          '-ss', start.toFixed(3),
          '-i', fullSourcePath,
          '-t', duration.toFixed(3),
          '-c:a', 'aac',
          '-b:a', '256k',
          '-ar', '48000',
          '-ac', '2',
          clipPath,
        ]);
      }
      sourcePath = clipPath;
    }
  } else {
    // B4, MD, 1812
    if (fs.existsSync(clipPath) && fs.existsSync(unfinishedPath)) {
      const hashClips = getHash(clipPath);
      const hashUnfinished = getHash(unfinishedPath);
      if (hashClips !== hashUnfinished) {
        throw new Error(`Conflict: ${id}.m4a differs between clips/ and unfinished/`);
      }
      sourcePath = clipPath;
    } else if (fs.existsSync(clipPath)) {
      sourcePath = clipPath;
    } else if (fs.existsSync(unfinishedPath)) {
      const hashBefore = getHash(unfinishedPath);
      fs.renameSync(unfinishedPath, clipPath);
      const hashAfter = getHash(clipPath);
      if (hashBefore !== hashAfter) {
        throw new Error(`Hash mismatch after moving ${id}.m4a`);
      }
      sourcePath = clipPath;
    } else {
      throw new Error(`Source ${id}.m4a not found in clips/ or unfinished/`);
    }
  }

  const probed = probeAudio(sourcePath);
  if (Math.abs(probed.duration - spec.sourceLength) > 0.10) {
    throw new Error(`Source length protection failed for ${id}: ${probed.duration}s vs ${spec.sourceLength}s`);
  }

  const outputDuration = spec.end - spec.start;
  const fadeStart = outputDuration - spec.fade;

  // Check if existing output is valid
  if (fs.existsSync(outputSpath)) {
    const outProbed = probeAudio(outputSpath);
    if (Math.abs(outProbed.duration - outputDuration) < 0.01) {
      return {
        originalHash: getHash(sourcePath),
        originalLength: probed.duration,
        clipStart: spec.start,
        clipEnd: spec.end,
        fade: spec.fade,
        outputLength: outProbed.duration,
      };
    } else {
      throw new Error(`Existing output ${outputSpath} is invalid and will not be overwritten`);
    }
  }

  // Process clip
  spawnSync(FFMPEG, [
    '-loglevel', 'error',
    '-ss', spec.start.toFixed(3),
    '-i', sourcePath,
    '-t', outputDuration.toFixed(3),
    '-af', `atrim=0:${outputDuration.toFixed(3)},asetpts=PTS-STARTPTS,afade=t=out:st=${fadeStart.toFixed(3)}:d=${spec.fade.toFixed(3)}`,
    '-c:a', 'aac',
    '-b:a', '256k',
    '-ar', '48000',
    '-ac', '2',
    outputSpath,
  ]);

  const finalProbed = probeAudio(outputSpath);
  return {
    originalHash: getHash(sourcePath),
    originalLength: probed.duration,
    clipStart: spec.start,
    clipEnd: spec.end,
    fade: spec.fade,
    outputLength: finalProbed.duration,
  };
}
