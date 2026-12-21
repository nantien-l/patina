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

export function getHash(filePath) {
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
    clipsDir,
    unfinishedDir,
    clipPath: path.join(clipsDir, `${id}.m4a`),
    unfinishedPath: path.join(unfinishedDir, `${id}.m4a`),
    outputSpath: path.join(process.cwd(), `patina/Clips/${id}.m4a`),
  };
}

export function selectSource(id, spec, paths) {
  const { clipPath, unfinishedPath, unfinishedDir } = paths;

  if (fs.existsSync(clipPath)) {
    return { sourcePath: clipPath, type: 'existing' };
  }

  if (fs.existsSync(unfinishedPath)) {
    return { sourcePath: unfinishedPath, type: 'precut' };
  }

  if (id === 'TRJ-clip1') {
    const fullSourcePath = path.join(unfinishedDir, spec.specialSource);
    if (fs.existsSync(fullSourcePath)) {
      return { sourcePath: fullSourcePath, type: 'full' };
    }
  }

  throw new Error(`Source ${id}.m4a not found in clips/ or unfinished/`);
}

export async function prepareClip(id) {
  const spec = clipSpecs[id];
  if (!spec) {
    throw new Error(`Unknown clip ID: ${id}`);
  }

  checkGitignore(id);

  const paths = resolvePaths(id);
  const { clipPath, unfinishedPath, outputSpath } = paths;

  let { sourcePath, type } = selectSource(id, spec, paths);

  if (type === 'precut') {
    if (sourcePath === unfinishedPath) {
      const hashBefore = getHash(unfinishedPath);
      fs.renameSync(unfinishedPath, clipPath);
      const hashAfter = getHash(clipPath);
      if (hashBefore !== hashAfter) {
        throw new Error(`Hash mismatch after moving ${id}.m4a`);
      }
    }
    sourcePath = clipPath;
  } else if (type === 'full') {
    const [start, end] = spec.specialRange;
    const duration = end - start;
    const tempPath = `${clipPath}.tmp.m4a`;

    const extractResult = spawnSync(FFMPEG, [
      '-loglevel', 'error',
      '-ss', start.toFixed(3),
      '-i', sourcePath,
      '-t', duration.toFixed(3),
      '-c:a', 'aac',
      '-b:a', '256k',
      '-ar', '48000',
      '-ac', '2',
      tempPath,
    ]);

    if (extractResult.status !== 0) {
      if (fs.existsSync(tempPath)) fs.unlinkSync(tempPath);
      throw new Error(`FFMPEG extraction failed: ${extractResult.stderr}`);
    }

    const probed = probeAudio(tempPath);
    if (Math.abs(probed.duration - duration) > 0.03) {
      if (fs.existsSync(tempPath)) fs.unlinkSync(tempPath);
      throw new Error(`Extracted clip duration ${probed.duration}s does not match expected ${duration}s`);
    }

    fs.renameSync(tempPath, clipPath);
    sourcePath = clipPath;
  }

  const probed = probeAudio(sourcePath);
  if (Math.abs(probed.duration - spec.sourceLength) > 0.10) {
    throw new Error(`Source length protection failed for ${id}: ${probed.duration}s vs ${spec.sourceLength}s`);
  }

  const outputDuration = spec.end - spec.start;
  const fadeStart = outputDuration - spec.fade;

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

  const processResult = spawnSync(FFMPEG, [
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

  if (processResult.status !== 0) {
    throw new Error(`FFMPEG processing failed: ${processResult.stderr}`);
  }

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
