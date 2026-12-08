class CancelOrder < Command
  around_call :wrap_in_transaction
end
