import { Order } from "./order"

export const mode = (o: Order) => (o.isDelivery ? "delivery" : "pickup")
