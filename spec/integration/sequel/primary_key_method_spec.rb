require 'support/sequel_models/bird'

describe 'When the primary key of a sequel model is a method' do
  before do
    SequelBird.clear_index!(true)
  end

  it 'finds the record' do
    falcon = SequelBird.create name: 'Falcon'

    expect(SequelBird.search('falcon').map(&:id)).to eq([falcon.id])
  end

  it 'sends each key once' do
    allow(SequelBird.index).to receive(:add_documents).and_call_original
    SequelBird.create name: 'Falcon'

    expect(SequelBird.index).to have_received(:add_documents) do |document|
      expect(document.keys).to contain_exactly('id', 'name', 'ms_id')
    end
  end
end
