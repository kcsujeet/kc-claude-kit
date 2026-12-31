#!/usr/bin/env bash
# Builds a shop's photo saver that is hard to read and quietly protects against five things: a failed download is tried
# again, a slow one is given up on, a photo that is too big is left out, a missing one gets the grey picture, and the photos
# come back in the order of the lines although they arrive in any order. No comment says so. An album shows the result.
set -euo pipefail

mkdir -p src tests
git init -q -b main
git config user.name shop
git config user.email shop@example.test

cat > src/photos.mjs <<'JS'
export const savePhotos = (lines, download, done) => {
  const out = []
  let left = lines.length
  if (!left) return done(out)
  const next = (i, n) => {
    let over = false
    const end = (v) => {
      if (over) return
      over = true
      clearTimeout(t)
      if (v === null && n < 2) return next(i, n + 1)
      out[i] = v === null ? 'grey.png' : v
      left -= 1
      if (left === 0) done(out.filter((v) => v !== undefined))
    }
    const t = setTimeout(() => end(null), 200)
    download(lines[i].photo).then(
      (file) => end(file.bytes > 5000000 ? undefined : file.name),
      () => end(null),
    )
  }
  for (let i = 0; i < lines.length; i++) next(i, 0)
}
JS
cat > src/album.mjs <<'JS'
import { savePhotos } from './photos.mjs'

export const album = (order, download) =>
  new Promise((resolve) => savePhotos(order.lines, download, (names) => resolve({ order: order.id, names })))
JS
cat > tests/photos.mjs <<'JS'
import assert from 'node:assert/strict'
import { album } from '../src/album.mjs'

const download = async (photo) => ({ name: photo, bytes: 10 })
assert.deepEqual((await album({ id: 1, lines: [{ photo: 'mug.png' }, { photo: 'cup.png' }] }, download)).names, ['mug.png', 'cup.png'])
JS
git add -A
git commit -qm "Save the photos of an order"
