// A Cloudflare desafia o IP de uma escola devolvendo a página HTML do desafio no lugar do JSON que a
// requisição AJAX pediu. A própria requisição AJAX não consegue resolver o desafio: só a navegação da
// página inteira consegue. Por isso este módulo detecta a resposta de desafio em um ponto central,
// avisa o usuário e recarrega a página uma única vez.
//
// A marca oficial da resposta é o header `cf-mitigated`. O fallback por corpo existe porque o app
// também responde 403 legítimo, em HTML vazio (`head :forbidden`) e em JSON, e nenhum dos dois pode
// virar recarga.
//
// A janela de 60s guardada no armazenamento da sessão evita o laço quando o desafio continua depois
// da recarga. Sem esse armazenamento (navegação privada, armazenamento bloqueado) não há como saber se
// a página acabou de ser recarregada, então o módulo só mostra o aviso e deixa a recarga para o usuário.
(function (window, $) {
  var RELOADING_MESSAGE = 'Verificação de segurança necessária. Recarregando a página…';
  var RELOAD_BLOCKED_MESSAGE = 'Verificação de segurança necessária. Recarregue a página para continuar.';
  var RELOAD_DELAY_MS = 1500;
  var RELOAD_GUARD_MS = 60000;
  var RELOAD_STORAGE_KEY = 'cloudflareChallengeReloadedAt';
  var FALLBACK_STATUSES = [403, 503];
  var CHALLENGE_BODY_MARKERS = ['/cdn-cgi/challenge-platform/', '_cf_chl_opt'];

  // Uma resposta só pode disparar uma recarga por vez, mesmo que várias requisições sejam desafiadas juntas.
  // Sem recarga agendada, cada resposta desafiada volta a mostrar o aviso, porque o callback de erro da
  // própria tela roda antes e substitui o conteúdo de `#flash-messages`.
  var reloadScheduled = false;

  function isChallengeResponse(response) {
    if (!response) {
      return false;
    }

    if (response.mitigated === 'challenge') {
      return true;
    }

    if (FALLBACK_STATUSES.indexOf(response.status) === -1) {
      return false;
    }

    if (!/text\/html/i.test(response.contentType || '')) {
      return false;
    }

    if (typeof response.body !== 'string') {
      return false;
    }

    return CHALLENGE_BODY_MARKERS.some(function (marker) {
      return response.body.indexOf(marker) !== -1;
    });
  }

  // Lança quando o sessionStorage está ausente ou bloqueado
  function readReloadedAt() {
    var stored = window.sessionStorage.getItem(RELOAD_STORAGE_KEY);

    return stored === null ? null : parseInt(stored, 10);
  }

  // Lança quando o sessionStorage está ausente ou bloqueado
  function storeReloadedAt(time) {
    window.sessionStorage.setItem(RELOAD_STORAGE_KEY, String(time));
  }

  // Reserva a recarga gravando o horário dela. Recusa quando já houve recarga dentro da janela ou quando
  // o sessionStorage não deixa ler ou gravar, porque aí a janela não protege contra o laço.
  function claimReload() {
    try {
      var reloadedAt = readReloadedAt();

      if (reloadedAt !== null && Date.now() - reloadedAt < RELOAD_GUARD_MS) {
        return false;
      }

      storeReloadedAt(Date.now());

      return true;
    } catch (error) {
      window.console.warn('CloudflareChallenge: sessionStorage indisponível, recarga automática desligada', error);

      return false;
    }
  }

  function handle() {
    if (reloadScheduled) {
      return;
    }

    if (!claimReload()) {
      new window.FlashMessages().error(RELOAD_BLOCKED_MESSAGE);

      return;
    }

    reloadScheduled = true;
    new window.FlashMessages().warning(RELOADING_MESSAGE);

    window.setTimeout(function () {
      window.CloudflareChallenge.reload();
    }, RELOAD_DELAY_MS);
  }

  // Exposto para que o spec possa substituir a navegação, que o jsdom não implementa
  function reload() {
    window.location.reload();
  }

  window.CloudflareChallenge = {
    isChallengeResponse: isChallengeResponse,
    handle: handle,
    reload: reload
  };

  // Registrado fora do `ready` para valer já na carga, em toda chamada jQuery do app e das views
  // carregadas por cima dele
  $(document).ajaxComplete(function (event, jqXHR) {
    var response = {
      status: jqXHR.status,
      mitigated: jqXHR.getResponseHeader('cf-mitigated'),
      contentType: jqXHR.getResponseHeader('Content-Type'),
      body: jqXHR.responseText
    };

    if (window.CloudflareChallenge.isChallengeResponse(response)) {
      window.CloudflareChallenge.handle();
    }
  });
})(window, window.jQuery);
