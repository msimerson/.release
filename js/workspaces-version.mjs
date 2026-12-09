#!/usr/bin/env node
// Lockstep workspaces: give every workspace the root package.json version
// move exact pins on another workspace with it (npm version --workspaces does not
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'

const root = JSON.parse(fs.readFileSync('package.json'))
const dirs = fs.globSync(root.workspaces).filter((d) => fs.existsSync(path.join(d, 'package.json')))
const files = dirs.map((d) => path.join(d, 'package.json')).sort()
const pkgs = files.map((f) => JSON.parse(fs.readFileSync(f)))
const names = new Set(pkgs.map((p) => p.name))
const exact = /^\d+\.\d+\.\d+(-[\w.]+)?$/

for (const [i, pkg] of pkgs.entries()) {
  pkg.version = root.version
  for (const field of ['dependencies', 'devDependencies', 'optionalDependencies', 'peerDependencies']) {
    for (const [dep, spec] of Object.entries(pkg[field] ?? {})) {
      if (names.has(dep) && exact.test(spec)) pkg[field][dep] = root.version
    }
  }
  fs.writeFileSync(files[i], `${JSON.stringify(pkg, null, 2)}\n`)
  console.log(files[i])
}

// --git-add: stage them here, so no shell splits a path with a space
if (process.argv.includes('--git-add')) execFileSync('git', ['add', '--', ...files], { stdio: 'inherit' })
