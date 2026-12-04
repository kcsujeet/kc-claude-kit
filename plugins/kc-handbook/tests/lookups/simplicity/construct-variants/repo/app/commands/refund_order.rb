class RefundOrder < Command
  def call
    Order.transaction do
      refund!
    end
  end
end
