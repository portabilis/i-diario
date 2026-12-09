/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/index.js, o handler das listagens com filtros remotos.
//
// A resposta de cada busca é um script (o index.js.erb da tela) que reescreve o #resources-tbody,
// e o jQuery o executa na ordem de chegada. Duas buscas em sequência rápida podem ter as respostas
// invertidas: sem cancelar a anterior, a mais antiga redesenha a tabela com o filtro que já mudou.

const fs = require('fs');
const path = require('path');

const JQUERY_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts/jquery.js');
const UNDERSCORE_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts/underscore.js');
const INDEX_PATH = path.resolve(__dirname, '../../app/assets/javascripts/index.js');

const FORM_HTML =
  '<form class="filterable_search_form" action="/avaliations" method="get">' +
  '<select id="filter_by_step" name="filter[by_step]">' +
  '<option value="child_school">Educação Infantil</option>' +
  '<option value="elementary_school">Ensino Fundamental</option>' +
  '</select>' +
  '</form>' +
  '<table><tbody id="resources-tbody"></tbody></table>';

let requests;

// O transporte XHR real não é usado no jsdom: cada requisição fica na lista para o teste decidir
// quando respondê-la, e o abort é observável pelo flag.
class FakeXHR {
  constructor() {
    this.readyState = 1;
    this.status = 0;
    this.aborted = false;

    requests.push(this);
  }

  open(method, url) {
    this.method = method;
    this.url = url;
  }

  setRequestHeader() {}

  send() {}

  abort() {
    this.aborted = true;
  }

  getAllResponseHeaders() {
    return 'Content-Type: text/javascript';
  }

  respond(body) {
    this.readyState = 4;
    this.status = 200;
    this.statusText = 'OK';
    this.responseText = body;
    this.onreadystatechange();
  }
}

function loadIntoWindow(file) {
  window.eval(fs.readFileSync(file, 'utf-8'));
}

function listingBody(text) {
  return `document.getElementById('resources-tbody').innerHTML = '${text}';`;
}

function listingText() {
  return document.getElementById('resources-tbody').innerHTML;
}

function selectStep(step) {
  window.jQuery('#filter_by_step').val(step).trigger('change');
}

beforeAll(async () => {
  loadIntoWindow(JQUERY_PATH);
  loadIntoWindow(UNDERSCORE_PATH);

  // o arquivo aplica o plugin tooltip do Bootstrap, que não é carregado neste teste
  window.jQuery.fn.tooltip = function () { return this; };

  document.body.innerHTML = FORM_HTML;

  await new Promise((resolve) => setTimeout(resolve, 0));

  loadIntoWindow(INDEX_PATH);

  await new Promise((resolve) => setTimeout(resolve, 0));
});

beforeEach(() => {
  requests = [];
  window.jQuery.ajaxSettings.xhr = () => new FakeXHR();
  document.getElementById('resources-tbody').innerHTML = '';
});

describe('the search of the filterable listing', () => {
  it('keeps the result of the latest search when an earlier response arrives later', () => {
    selectStep('child_school');
    selectStep('elementary_school');

    expect(requests).toHaveLength(2);

    requests[1].respond(listingBody('elementary_school'));
    requests[0].respond(listingBody('child_school'));

    expect(listingText()).toBe('elementary_school');
  });

  it('aborts the previous search when a new one is fired', () => {
    selectStep('child_school');
    selectStep('elementary_school');

    expect(requests).toHaveLength(2);
    expect(requests[0].aborted).toBe(true);
    expect(requests[1].aborted).toBe(false);
    expect(requests[1].url).toContain('filter%5Bby_step%5D=elementary_school');
  });

  it('does not abort a search that already finished', () => {
    selectStep('child_school');
    requests[0].respond(listingBody('child_school'));

    selectStep('elementary_school');

    expect(requests).toHaveLength(2);
    expect(requests[0].aborted).toBe(false);
  });

  it('keeps the result of the latest submission when an earlier response arrives later', () => {
    window.jQuery('#filter_by_step').val('child_school');
    window.jQuery('form.filterable_search_form').submit();
    window.jQuery('#filter_by_step').val('elementary_school');
    window.jQuery('form.filterable_search_form').submit();

    expect(requests).toHaveLength(2);

    requests[1].respond(listingBody('elementary_school'));
    requests[0].respond(listingBody('child_school'));

    expect(listingText()).toBe('elementary_school');
  });
});
