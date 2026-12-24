/** the café's regulars, busy with their own work */
export interface Patron {
  shirt: string
  hair: string
  skin: string
  prop: 'laptop' | 'book' | 'notebook' | 'headphones'
  long?: boolean
}

export const PATRONS: Patron[] = [
  { shirt: '#e98a6b', hair: '#2b1d16', skin: '#f2c9a5', prop: 'book', long: true },
  { shirt: '#6b8fe9', hair: '#6b4426', skin: '#d9a47c', prop: 'laptop' },
  { shirt: '#7fbf8e', hair: '#a4572f', skin: '#f6d6bd', prop: 'notebook', long: true },
  { shirt: '#b88be0', hair: '#141414', skin: '#b57c55', prop: 'headphones' },
]
