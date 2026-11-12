require 'rails_helper'

RSpec.describe PositionedLayout::LogoImage, type: :service do
  let(:entity_configuration) { EntityConfiguration.new }
  let(:png) { File.binread(Rails.root.join('spec/fixtures/image.png')) }

  def stub_logo(data)
    allow(entity_configuration).to receive(:cached_logo_data).and_return(data: data, content_type: 'image/png')
    allow(entity_configuration).to receive(:logo_base64_data_uri).and_return('data:image/png;base64,AAA')
  end

  it 'fits the logo in the box keeping the proportion, as Prawn draws it' do
    stub_logo(png)
    info = Prawn::Images::PNG.new(png)
    expected = info.calc_image_dimensions(fit: [50, 50])

    logo = described_class.call(entity_configuration, fit: [50, 50])

    expect([logo[:width], logo[:height]]).to eq(expected)
    expect([logo[:width], logo[:height]].max).to be_within(1.0e-9).of(50)
    expect(logo[:src]).to eq('data:image/png;base64,AAA')
  end

  it 'has no logo when the entity has none' do
    expect(described_class.call(nil, fit: [50, 50])).to be_nil
    expect(described_class.call(entity_configuration, fit: [50, 50])).to be_nil
  end

  it 'has no logo and does not notify when Prawn does not read the format' do
    stub_logo('GIF89a'.b)
    expect(Honeybadger).not_to receive(:notify)

    expect(described_class.call(entity_configuration, fit: [50, 50])).to be_nil
  end

  it 'has no logo and notifies when the file is truncated' do
    stub_logo(png[0, 60])
    allow(Honeybadger).to receive(:notify)

    expect(described_class.call(entity_configuration, fit: [50, 50])).to be_nil
    expect(Honeybadger).to have_received(:notify)
  end
end
