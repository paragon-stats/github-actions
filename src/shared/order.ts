import { Buffer } from 'node:buffer'

// Code-point order, the order Python's sorted() gives: UTF-8 bytes compare in
// the same order as the code points they encode, and no locale takes part, so
// the result is the same on every runner. A plain sort() compares UTF-16 code
// units, which puts an emoji before U+FFFD.
export function byCodePoint(left: string, right: string): number {
  return Buffer.compare(Buffer.from(left, 'utf8'), Buffer.from(right, 'utf8'))
}
