export const isOrderPaid = (order: Order) => order.status === 'paid'
export const formatOrderTotal = (order: Order) => String(order.total)
