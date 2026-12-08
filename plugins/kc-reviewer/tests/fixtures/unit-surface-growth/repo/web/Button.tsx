export interface ButtonProps {
  label: string
  onClick: () => void
  tone?: string
}

const defaults = {
  size: 'big',
}

export interface ButtonRow {
  id: number
  width: number
}
