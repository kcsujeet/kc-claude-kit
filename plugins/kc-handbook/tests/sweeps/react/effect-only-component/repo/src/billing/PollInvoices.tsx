import { useEffect } from 'react'

const POLL_INTERVAL_MS = 5000

export const PollInvoices = () => {
  useEffect(() => {
    const timer = setInterval(refresh, POLL_INTERVAL_MS)
    return () => clearInterval(timer)
  }, [])
  return null
}
