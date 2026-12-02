module PositionedLayout
  # Encaixa a grade de um relatório posicionado nos pixels da folha A4, como o visualizador de PDF do
  # Chrome a desenha em 100%. Cada borda de célula vira um segmento de 1px, uma vez só e no centro do
  # pixel, como a borda de 1px das tabelas dos demais relatórios no motor: linha em posição
  # fracionária, ou repetida pela célula vizinha, sai mais grossa ou mais fina conforme onde cai.
  module PixelGrid
    PAGE_WIDTH = 595.28
    PAGE_HEIGHT = 841.89
    # O visualizador desenha a folha com um número inteiro de pixels, arredondando para baixo os
    # 793,7 x 1122,5 da conta a 96 dpi: 793 x 1122. O pixel da folha é esse tamanho dividido pela
    # quantidade de pixels, diferente na largura e na altura.
    PAGE_PIXELS_WIDE = 793
    PAGE_PIXELS_HIGH = 1122
    PIXEL_WIDTH = PAGE_WIDTH / PAGE_PIXELS_WIDE
    PIXEL_HEIGHT = PAGE_HEIGHT / PAGE_PIXELS_HIGH
    LINE_WIDTH = 0.75

    module_function

    # Segmentos [x1, y1, x2, y2] das bordas dos retângulos, sem repetição. Cada retângulo diz em
    # `borders` quais lados têm borda ('T', 'B', 'L', 'R').
    def lines(rects)
      rects.flat_map { |rect| sides(snap(rect)) }.uniq
    end

    # Retângulo com as bordas no centro do pixel mais próximo; o fundo vai de linha a linha.
    def snap(rect)
      left = pixel_center(rect[:x], PIXEL_WIDTH)
      top = pixel_center(rect[:y], PIXEL_HEIGHT)
      right = pixel_center(rect[:x] + rect[:width], PIXEL_WIDTH)
      bottom = pixel_center(rect[:y] + rect[:height], PIXEL_HEIGHT)

      rect.merge(x: left, y: top, width: (right - left).round(4), height: (bottom - top).round(4))
    end

    def sides(rect)
      left = rect[:x]
      top = rect[:y]
      right = left + rect[:width]
      bottom = top + rect[:height]
      sides = { 'T' => [left, top, right, top], 'B' => [left, bottom, right, bottom],
                'L' => [left, top, left, bottom], 'R' => [right, top, right, bottom] }

      sides.values_at(*rect[:borders].chars)
    end

    def pixel_center(value, pixel)
      ((((value / pixel) - 0.5).round + 0.5) * pixel).round(4)
    end
  end
end
