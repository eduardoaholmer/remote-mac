// @vitest-environment node
import { expect, it } from 'vitest'
import { matches } from '@/features/apps/search'
import { formatSize, previewOf } from './format'

it.each([
  [0, '0 bytes'],
  [999, '999 bytes'],
  [1500, '2 KB'],
  [999_600, '1 MB'],
  [2_340_000, '2,3 MB'],
  [150_000_000, '150 MB'],
])('%d vira %s', (bytes, text) => expect(formatSize(bytes)).toBe(text))

it.each([
  ['foto.heic', 'image/heic', 10, 'image'],
  ['index.ts', 'video/mp2t', 10, 'text'],
  ['notas.md', 'application/octet-stream', 10, 'text'],
  ['dados.json', 'application/json', 10, 'text'],
  ['enorme.log', 'text/plain', 5_000_000, null],
  ['filme.mp4', 'video/mp4', 10, 'video'],
  ['contrato.pdf', 'application/pdf', 10, null],
  ['pagina.html', 'text/html', 10, 'text'],
])('%s mostra como %s', (name, type, size, preview) => expect(previewOf({ name, type, size })).toBe(preview))

it('busca sem acento nem maiúsculas', () => {
  expect(matches('Música', 'musi')).toBe(true)
  expect(matches('Calculadora', ' CALC ')).toBe(true)
  expect(matches('Notas', 'mapa')).toBe(false)
})
