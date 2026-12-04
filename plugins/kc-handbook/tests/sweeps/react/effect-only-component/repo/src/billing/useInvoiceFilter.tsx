export function useInvoiceFilter(filter?: string) {
  if (!filter) return null
  return filter.trim()
}
