import { useEffect } from 'react'

export function TrackPageView({ page }: { page: string }) {
  useEffect(() => {
    track('page_viewed', { page })
  }, [page])
  return null
}
