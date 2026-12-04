import { useEffect } from 'react'

export const PollInvoices = () => {
  useEffect(() => {
    const timer = setInterval(refresh, 5000)
    return () => clearInterval(timer)
  }, [])
  return null
}
