# O config/honeybadger.yml dos servidores é o arquivo compartilhado do deploy (chave da API e
# breadcrumbs), e o ambiente vem do RAILS_ENV. O limiar do Sidekiq fica aqui para valer em todo
# ambiente sem depender desse arquivo.
#
# Honeybadger.configure grava a chave sidekiq.attempt_threshold e o hook before_notify, na camada
# Ruby da configuração do Honeybadger 5.5. Essa camada é consultada antes do ambiente e do arquivo,
# então o valor daqui vence HONEYBADGER_SIDEKIQ_ATTEMPT_THRESHOLD e um sidekiq.attempt_threshold no
# honeybadger.yml; api_key, env e as demais chaves continuam vindo do arquivo e do ambiente.
#
# O limiar vale para todo job do Sidekiq: o alerta sai a partir da tentativa de número igual ao
# menor valor entre o `retry` do job e o limiar.
# - Workers de confirmação de frequência por e-mail (`retry: 8`) e workers com `retry` menor
#   alertam só na última tentativa que têm.
# - Jobs com o retry padrão do Sidekiq (25) não alertam nas oito primeiras execuções e alertam a
#   cada tentativa a partir da oitava retentativa.
# - Jobs com `retry: false` alertam em toda falha.
#
# Exceção que responde a `honeybadger_fingerprint` escolhe a própria falha no Honeybadger, inclusive
# quando quem notifica é o tratador de erros do Sidekiq, que não aceita fingerprint. Sem o método, vale
# o agrupamento padrão (classe e ponto do código).
Honeybadger.configure do |config|
  config.sidekiq.attempt_threshold = 8

  config.before_notify do |notice|
    exception = notice.exception
    notice.fingerprint = exception.honeybadger_fingerprint if exception.respond_to?(:honeybadger_fingerprint)
  end
end
