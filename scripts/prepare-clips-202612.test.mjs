import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import fs from 'node:fs';
import { clipSpecs, resolvePaths, checkGitignore, selectSource } from './prepare-clips-202612.mjs';

test('clipSpecs validation', () => {
  const expectedIds = ['B4-1-ending', 'MD-clip', '1812-clip1', 'TRJ-clip1'];
  const actualIds = Object.keys(clipSpecs);
  
  assert.strictEqual(actualIds.length, 4, 'Should have exactly 4 clip specs');
  assert.deepStrictEqual(actualIds.sort(), expectedIds.sort(), 'Should contain the correct clip IDs');

  for (const id of actualIds) {
    const spec = clipSpecs[id];
    const outputLength = spec.end - spec.start;
    assert.ok(spec.fade > 0 && spec.fade < 1, `Fade for ${id} should be between 0 and 1 second`);
    
    if (id === 'B4-1-ending') {
      assert.strictEqual(outputLength, 122.00, 'B4-1-ending output length should be 122.00');
    } else if (id === 'MD-clip') {
      assert.strictEqual(outputLength, 55.60, 'MD-clip output length should be 55.60');
    } else if (id === '1812-clip1') {
      assert.strictEqual(outputLength, 88.00, '1812-clip1 output length should be 88.00');
    } else if (id === 'TRJ-clip1') {
      assert.strictEqual(outputLength, 24.00, 'TRJ-clip1 output length should be 24.00');
    }
  }
});

test('resolvePaths isolation', () => {
  const id = 'B4-1-ending';
  const paths = resolvePaths(id);
  
  assert.ok(paths.clipPath.includes('recordings/clips/B4-1-ending.m4a'), 'clipPath should be in recordings/clips/');
  assert.ok(paths.unfinishedPath.includes('recordings/unfinished/B4-1-ending.m4a'), 'unfinishedPath should be in recordings/unfinished/');
  assert.ok(paths.outputSpath.includes('patina/Clips/B4-1-ending.m4a'), 'outputSpath should be in patina/Clips/');
});

test('source selection logic', () => {
  const id = 'TRJ-clip1';
  const spec = clipSpecs[id];
  const paths = resolvePaths(id);
  
  const originalExistsSync = fs.existsSync;
  const mockExists = (p) => {
    if (p === paths.clipPath) return false;
    if (p === paths.unfinishedPath) return false;
    if (p === path.join(paths.unfinishedDir, spec.specialSource)) return true;
    return originalExistsSync(p);
  };
  
  fs.existsSync = mockExists;
  try {
    const result = selectSource(id, spec, paths);
    assert.strictEqual(result.type, 'full', 'Should select full recording when precuts are missing');
    assert.strictEqual(result.sourcePath, path.join(paths.unfinishedDir, spec.specialSource));
  } finally {
    fs.existsSync = originalExistsSync;
  }
});

test('source selection priority: precut over full', () => {
  const id = 'TRJ-clip1';
  const spec = clipSpecs[id];
  const paths = resolvePaths(id);
  
  const originalExistsSync = fs.existsSync;
  const mockExists = (p) => {
    if (p === paths.clipPath) return false;
    if (p === paths.unfinishedPath) return true;
    if (p === path.join(paths.unfinishedDir, spec.specialSource)) return true;
    return originalExistsSync(p);
  };
  
  fs.existsSync = mockExists;
  try {
    const result = selectSource(id, spec, paths);
    assert.strictEqual(result.type, 'precut', 'Should prioritize precut over full recording');
    assert.strictEqual(result.sourcePath, paths.unfinishedPath);
  } finally {
    fs.existsSync = originalExistsSync;
  }
});

test('source selection priority: existing over precut', () => {
  const id = 'TRJ-clip1';
  const spec = clipSpecs[id];
  const paths = resolvePaths(id);
  
  const originalExistsSync = fs.existsSync;
  const mockExists = (p) => {
    if (p === paths.clipPath) return true;
    if (p === paths.unfinishedPath) return true;
    if (p === path.join(paths.unfinishedDir, spec.specialSource)) return true;
    return originalExistsSync(p);
  };
  
  fs.existsSync = mockExists;
  try {
    const result = selectSource(id, spec, paths);
    assert.strictEqual(result.type, 'existing', 'Should prioritize existing clip over precut');
    assert.strictEqual(result.sourcePath, paths.clipPath);
  } finally {
    fs.existsSync = originalExistsSync;
  }
});

test('unknown ID rejection', () => {
  const unknownId = 'Unknown-Clip';
  const spec = clipSpecs[unknownId];
  assert.strictEqual(spec, undefined, 'Unknown ID should not have a spec');
});

test('gitignore verification', () => {
  const expectedIds = ['B4-1-ending', 'MD-clip', '1812-clip1', 'TRJ-clip1'];
  for (const id of expectedIds) {
    assert.doesNotThrow(() => checkGitignore(id), `Clip ${id} paths should be ignored by Git`);
  }
});
