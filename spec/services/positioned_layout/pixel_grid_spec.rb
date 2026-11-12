require 'rails_helper'

RSpec.describe PositionedLayout::PixelGrid, type: :service do
  let(:pixel_width) { described_class::PIXEL_WIDTH }
  let(:pixel_height) { described_class::PIXEL_HEIGHT }

  def in_pixel_center?(value, pixel)
    ((value / pixel) - 0.5).round(3) == ((value / pixel) - 0.5).round
  end

  describe '.snap' do
    it 'moves every edge of the rectangle to the center of the nearest pixel' do
      rect = described_class.snap(x: 14.17, y: 20.3, width: 100.25, height: 33.1, borders: 'LRTB')

      expect([rect[:x], rect[:x] + rect[:width]].all? { |x| in_pixel_center?(x, pixel_width) }).to be(true)
      expect([rect[:y], rect[:y] + rect[:height]].all? { |y| in_pixel_center?(y, pixel_height) }).to be(true)
      expect(rect[:x]).to be_within(pixel_width / 2).of(14.17)
      expect(rect[:borders]).to eq('LRTB')
    end
  end

  describe '.lines' do
    it 'draws only the sides listed in the borders' do
      lines = described_class.lines([{ x: 10, y: 10, width: 50, height: 20, borders: 'LRT' }])

      expect(lines.size).to eq(3)
      expect(lines.map { |x1, y1, x2, y2| [x1 == x2, y1 == y2] }).to contain_exactly(
        [true, false], [true, false], [false, true]
      )
    end

    it 'draws the side shared by two neighbor cells once' do
      left = { x: 10, y: 10, width: 50, height: 20, borders: 'LRTB' }
      right = { x: 60, y: 10, width: 50, height: 20, borders: 'LRTB' }

      expect(described_class.lines([left, right]).size).to eq(7)
    end
  end
end
