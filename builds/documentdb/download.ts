#!/usr/bin/env -S npx tsx
import { spawnSync } from 'node:child_process'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

let version = '1.0.0'
let output = './dist'
let platforms = [`${process.platform}-${process.arch}`]
const args = process.argv.slice(2)
for (let index = 0; index < args.length; index++) {
  const argument = args[index]
  switch (argument) {
    case '--':
      break
    case '--version':
      version = args[++index] ?? ''
      break
    case '--platform':
      platforms = [args[++index] ?? '']
      break
    case '--output':
      output = args[++index] ?? ''
      break
    case '--all-platforms':
      // Legacy Docker build matrix. Mac requires a separate native invocation.
      platforms = ['linux-x64', 'linux-arm64']
      break
    default:
      throw new Error(`Unknown argument: ${argument}`)
  }
}
if (!['1.0.0', '1.2.0'].includes(version) || !output)
  throw new Error(
    'DocumentDB requires version 1.0.0 or 1.2.0 and a non-empty output path',
  )
// Validate every target before starting any expensive source build.
for (const platform of platforms) {
  if (!['linux-x64', 'linux-arm64', 'darwin-arm64'].includes(platform))
    throw new Error(`Native DocumentDB is not available for ${platform}`)
  if (version === '1.2.0' && platform === 'darwin-arm64')
    throw new Error(
      'DocumentDB 1.2.0 is only available for native Linux builds',
    )
  if (
    platform === 'darwin-arm64' &&
    (process.platform !== 'darwin' || process.arch !== 'arm64')
  )
    throw new Error(
      'DocumentDB darwin-arm64 requires a native Apple Silicon build host',
    )
}
for (const platform of platforms) {
  const scriptDir = dirname(fileURLToPath(import.meta.url))
  const buildArgs =
    platform === 'darwin-arm64'
      ? [join(scriptDir, 'build-macos.sh'), output]
      : [
          join(scriptDir, 'build-local.sh'),
          '--version',
          version,
          '--platform',
          platform,
          '--output',
          output,
        ]
  const result = spawnSync('/bin/bash', buildArgs, { stdio: 'inherit' })
  if (result.error) throw result.error
  if (result.status !== 0)
    throw new Error(
      `DocumentDB ${platform} build failed; no partial release may be published`,
    )
}
