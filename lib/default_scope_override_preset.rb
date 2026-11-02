# TODO: Remover este arquivo depois de atualizar para Rails >=5.2
#
# O ActiveRecord 5.0 grava default_scope_override na primeira consulta de cada model
# (build_default_scope), e o setter do class_attribute executa undef_method no leitor antes de
# redefini-lo: outra thread que consulte o mesmo model nessa janela recebe NoMethodError.
# Gravar o valor no boot, antes de qualquer thread atender request ou job, fecha a janela.
# O cálculo é o mesmo do build_default_scope: o model que usa o macro default_scope tem o módulo
# ClassMethods como dono do método, e o que redefine self.default_scope tem a própria singleton
# como dono. Por isso a comparação é Base.is_a?(owner) e não Base == owner.
module DefaultScopeOverridePreset
  def self.call
    ActiveRecord::Base.descendants.each do |model|
      next if model.abstract_class? || !model.default_scope_override.nil?

      model.default_scope_override = !ActiveRecord::Base.is_a?(model.method(:default_scope).owner)
    end
  end
end
