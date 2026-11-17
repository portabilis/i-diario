# frozen_string_literal: true

module ProductAnalytics
  # Tela de entrada de cada item do menu: (controller, ação) => tipo do menu de primeiro nível.
  #
  # Lido do menu que uma instância de Navigation::Base carrega, e não de Navigation::Base::MENU nem do
  # YAML: um decorator pode trocar o menu inteiro no initialize, e os itens dele também contam. A ação
  # de entrada é a do `path` do item (index, new ou edit), resolvida pelas rotas.
  class MenuMap
    ROUTING_ERRORS = [
      NoMethodError,
      ArgumentError,
      ActionController::RoutingError,
      ActionController::UrlGenerationError
    ].freeze

    # O menu não depende do usuário: o render só seria usado para desenhar, e aqui nada é desenhado.
    class NullRender
      def initialize(*); end
    end

    class << self
      def module_for(controller_path, action_name)
        entry_points[[controller_path, action_name]]
      end

      def entry_points
        @entry_points ||= build
      end

      private

      def build
        menu_in_use.each_with_object({}) do |item, entry_points|
          menu = item['menu']

          menu_paths(menu).each do |path_helper|
            route = recognize(path_helper)
            entry_points[route] ||= menu['type'] if route
          end
        end
      end

      def menu_in_use
        Navigation::Base.new(:dashboard, nil, NullRender).send(:navigation)
      end

      def menu_paths(menu)
        submenus = Array(menu['submenus']).flat_map { |submenu| menu_paths(submenu['menu']) }

        [menu['path'], *submenus].compact
      end

      # Item cujo path não gera URL sem parâmetro (ou não existe) fica fora do mapa.
      def recognize(path_helper)
        url = Rails.application.routes.url_helpers.public_send(path_helper)
        route = Rails.application.routes.recognize_path(url, method: :get)

        [route[:controller], route[:action]]
      rescue *ROUTING_ERRORS
        nil
      end
    end
  end
end
