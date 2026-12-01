class Orders
  def total(order, currency)
    order.sum
  end

  def tax(order) # rounded
    order.tax
  end
end
