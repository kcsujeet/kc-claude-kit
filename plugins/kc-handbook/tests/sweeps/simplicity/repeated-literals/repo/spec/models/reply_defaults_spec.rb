RSpec.describe ReplyDefaults do
  it 'greets' do
    expect(described_class.new.greeting).to eq('Thank you for your order, we will confirm it shortly.')
    expect(status).to eq('pending')
  end
end
