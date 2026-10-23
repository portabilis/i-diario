/**
 * @jest-environment jsdom
 */

// O desafio da Cloudflare chega como página HTML no lugar do JSON pedido pela requisição AJAX, e a
// requisição em si nunca resolve o desafio: só a navegação da página inteira consegue. O módulo
// centraliza a detecção e a recarga única.

const path = require('path');
const fs = require('fs');

const {
  loadVendor,
  loadIntoWindow
} = require('./support/vendor_environment');

const MODULE_PATH = path.resolve(__dirname, '../../app/assets/javascripts/cloudflare_challenge.js');
const FLASH_MESSAGES_PATH = path.resolve(__dirname, '../../app/assets/javascripts/flash_messages.js');

const RELOADING_MESSAGE = 'Verificação de segurança necessária. Recarregando a página…';
const RELOAD_BLOCKED_MESSAGE = 'Verificação de segurança necessária. Recarregue a página para continuar.';

function loadModule() {
  loadIntoWindow(MODULE_PATH);
}

function flashMessagesHtml() {
  return $("#flash-messages").html() || '';
}

describe('CloudflareChallenge', () => {
  beforeAll(() => {
    loadVendor('jquery');
    loadVendor('underscore');
    loadIntoWindow(FLASH_MESSAGES_PATH);
  });

  beforeEach(() => {
    document.body.innerHTML = '<div id="flash-messages"></div>';
    window.sessionStorage.clear();
    window.jQuery(document).off('ajaxComplete');
    jest.useFakeTimers();

    // recarregar o módulo zera a flag de recarga em memória a cada exemplo
    delete window.CloudflareChallenge;
    loadModule();
    jest.spyOn(window.CloudflareChallenge, 'reload').mockImplementation(() => {});
  });

  afterEach(() => {
    jest.useRealTimers();
    jest.restoreAllMocks();
  });

  describe('isChallengeResponse', () => {
    it('detects the challenge by the cf-mitigated header', () => {
      expect(window.CloudflareChallenge.isChallengeResponse({
        status: 403,
        mitigated: 'challenge',
        contentType: 'text/html',
        body: '<html></html>'
      })).toBe(true);
    });

    it('detects the challenge by the body marker on a 403 html response', () => {
      expect(window.CloudflareChallenge.isChallengeResponse({
        status: 403,
        mitigated: null,
        contentType: 'text/html; charset=UTF-8',
        body: '<script src="/cdn-cgi/challenge-platform/h/b/orchestrate/chl_page/v1"></script>'
      })).toBe(true);
    });

    it('detects the challenge by the body marker on a 503 html response', () => {
      expect(window.CloudflareChallenge.isChallengeResponse({
        status: 503,
        mitigated: null,
        contentType: 'text/html',
        body: '<script>window._cf_chl_opt = { cvId: "2" };</script>'
      })).toBe(true);
    });

    it('ignores an empty html 403, which is the app own forbidden response', () => {
      expect(window.CloudflareChallenge.isChallengeResponse({
        status: 403,
        mitigated: null,
        contentType: 'text/html',
        body: ''
      })).toBe(false);
    });

    it('ignores a json 403', () => {
      expect(window.CloudflareChallenge.isChallengeResponse({
        status: 403,
        mitigated: null,
        contentType: 'application/json',
        body: '{"error":"x"}'
      })).toBe(false);
    });

    it('ignores a successful json response', () => {
      expect(window.CloudflareChallenge.isChallengeResponse({
        status: 200,
        mitigated: null,
        contentType: 'application/json',
        body: '{}'
      })).toBe(false);
    });
  });

  describe('handle', () => {
    it('warns the user and reloads the page once after the delay', () => {
      window.CloudflareChallenge.handle();

      expect(flashMessagesHtml()).toContain(RELOADING_MESSAGE);
      expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();

      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).toHaveBeenCalledTimes(1);
    });

    it('reloads only once when several responses are challenged at the same time', () => {
      window.CloudflareChallenge.handle();
      window.CloudflareChallenge.handle();
      window.CloudflareChallenge.handle();

      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).toHaveBeenCalledTimes(1);
    });

    it('does not reload again when a reload already happened less than 60s ago', () => {
      window.sessionStorage.setItem('cloudflareChallengeReloadedAt', String(Date.now() - 30000));

      window.CloudflareChallenge.handle();
      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();
      expect(flashMessagesHtml()).toContain(RELOAD_BLOCKED_MESSAGE);
    });

    it('shows the manual reload notice again when a later challenged response replaced it', () => {
      window.sessionStorage.setItem('cloudflareChallengeReloadedAt', String(Date.now() - 30000));

      window.CloudflareChallenge.handle();
      // o callback de erro da própria tela roda antes do handler global e troca a mensagem
      new window.FlashMessages().error('Ocorreu um erro ao buscar as disciplinas da turma selecionada.');
      window.CloudflareChallenge.handle();

      expect(flashMessagesHtml()).toContain(RELOAD_BLOCKED_MESSAGE);
      expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();
    });

    it('reloads again when the previous reload is older than 60s', () => {
      window.sessionStorage.setItem('cloudflareChallengeReloadedAt', String(Date.now() - 90000));

      window.CloudflareChallenge.handle();
      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).toHaveBeenCalledTimes(1);
    });

    // Sem sessionStorage a janela de 60s não sobrevive à recarga, e recarregar abriria o laço
    describe('when sessionStorage is unavailable', () => {
      beforeEach(() => {
        jest.spyOn(window.console, 'warn').mockImplementation(() => {});
      });

      function expectBlockedWithoutReload() {
        window.CloudflareChallenge.handle();
        jest.advanceTimersByTime(1500);

        expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();
        expect(flashMessagesHtml()).toContain(RELOAD_BLOCKED_MESSAGE);
        expect(flashMessagesHtml()).toContain('alert-danger');
        expect(flashMessagesHtml()).not.toContain(RELOADING_MESSAGE);
      }

      it('shows the manual reload notice when reading throws', () => {
        jest.spyOn(Storage.prototype, 'getItem').mockImplementation(() => {
          throw new DOMException('The operation is insecure.', 'SecurityError');
        });

        expectBlockedWithoutReload();
      });

      it('shows the manual reload notice when writing throws', () => {
        jest.spyOn(Storage.prototype, 'setItem').mockImplementation(() => {
          throw new DOMException('The quota has been exceeded.', 'QuotaExceededError');
        });

        expectBlockedWithoutReload();
      });

      it('shows the manual reload notice when sessionStorage is missing', () => {
        jest.spyOn(window, 'sessionStorage', 'get').mockReturnValue(undefined);

        expectBlockedWithoutReload();
      });

      it('keeps showing the notice on every challenged response without ever reloading', () => {
        jest.spyOn(window, 'sessionStorage', 'get').mockReturnValue(undefined);

        window.CloudflareChallenge.handle();
        new window.FlashMessages().error('Ocorreu um erro ao buscar as disciplinas da turma selecionada.');
        window.CloudflareChallenge.handle();
        jest.advanceTimersByTime(1500);

        expect(flashMessagesHtml()).toContain(RELOAD_BLOCKED_MESSAGE);
        expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();
      });
    });
  });

  describe('global ajax handler', () => {
    function triggerComplete(attributes) {
      const headers = attributes.headers || {};

      const jqXHR = {
        status: attributes.status,
        responseText: attributes.body || '',
        getResponseHeader: (name) => headers[name] || null
      };

      window.jQuery(document).trigger('ajaxComplete', [jqXHR, {}]);
    }

    it('handles a challenged response from any ajax call', () => {
      triggerComplete({
        status: 403,
        headers: { 'cf-mitigated': 'challenge', 'Content-Type': 'text/html' }
      });

      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).toHaveBeenCalledTimes(1);
    });

    it('leaves a normal json response alone', () => {
      triggerComplete({
        status: 200,
        headers: { 'Content-Type': 'application/json' },
        body: '{"classrooms":[]}'
      });

      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();
      expect(flashMessagesHtml()).not.toContain(RELOADING_MESSAGE);
    });

    it('leaves the empty html 403 of the app alone', () => {
      triggerComplete({
        status: 403,
        headers: { 'Content-Type': 'text/html' },
        body: ''
      });

      jest.advanceTimersByTime(1500);

      expect(window.CloudflareChallenge.reload).not.toHaveBeenCalled();
    });
  });
});
