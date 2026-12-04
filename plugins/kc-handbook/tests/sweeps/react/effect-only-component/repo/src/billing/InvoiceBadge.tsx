import { useEffect, useState } from 'react'

export function InvoiceBadge({ id }: { id: string }) {
  const [seen, setSeen] = useState(false)
  useEffect(() => setSeen(true), [id])
  if (!seen) return null
  return (
    <span>{id}</span>
  )
}
