import type { Order } from './order'
const isPaidOrder = (order: Order) => order.status === 'paid'
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+$/
export const describeOrder = (order: Order) => (isPaidOrder(order) ? 'Paid' : 'Due')
export const countLines = (order: Order) => order.lines.length
