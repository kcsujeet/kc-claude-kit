export const isLate = (shipment: Shipment) => shipment.state === 'overdue'
export const lateFee = (shipment: Shipment) => shipment.days * 5
