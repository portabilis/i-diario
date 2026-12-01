/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/complementary_exams/form.js: as configurações de avaliação
// complementar dependem de turma, disciplina e etapa, e a busca precisa sair qualquer que seja o
// último dos três campos preenchido.

const fs = require('fs');
const path = require('path');
const { loadVendorEnvironment } = require('./support/vendor_environment');

const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/complementary_exams/form.js'
);

const scriptSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');

function formHtml() {
  return `
    <form>
      <input id="complementary_exam_classroom_id" type="hidden" value="10">
      <input id="complementary_exam_discipline_id" type="hidden" value="">
      <input id="complementary_exam_step_id" type="hidden" value="">
      <input id="complementary_exam_complementary_exam_setting_id" type="hidden" value="">
      <input id="complementary_exam_recorded_at" type="text" value="">
      <table><tbody id="complementary-exam-students"></tbody></table>
      <button id="exam-save"></button>
    </form>
  `;
}

// O select2 real não roda no jsdom; o stub só cobre as chamadas que a tela faz.
function stubPlugins() {
  const $ = window.jQuery;

  $.fn.select2 = function (option, value) {
    if (option === 'val' && value === undefined) return this.val();
    if (option === 'val') this.val(value);

    return this;
  };
}

function stubGlobals() {
  window.FlashMessages = function () {
    this.error = jest.fn();
  };
  window.Routes = {
    settings_complementary_exams_pt_br_path: () => '/complementary_exams/settings',
    complementary_exam_setting_pt_br_path: (params) => `/complementary_exam_settings/${params.id}`
  };
}

// Guarda o callback de sucesso de cada busca para o spec decidir a ordem das respostas
function stubGetJSON() {
  window.jQuery.getJSON = jest.fn(() => {
    const request = {
      success: (callback) => {
        request.respond = callback;
        return request;
      },
      fail: () => request
    };

    return request;
  });
}

function settingsRequests() {
  return window.jQuery.getJSON.mock.results
    .filter((_result, index) => window.jQuery.getJSON.mock.calls[index][0] === '/complementary_exams/settings')
    .map((result) => result.value);
}

function settingsResponse(id) {
  return { complementary_exams: [{ id: id, description: `Avaliação ${id}` }] };
}

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const $ = (selector) => window.jQuery(selector);

beforeAll(async () => {
  await loadVendorEnvironment();
});

beforeEach(async () => {
  document.body.innerHTML = formHtml();
  stubGlobals();
  stubPlugins();
  stubGetJSON();
  window.eval(scriptSource);
  await flush();
});

describe('settings fetch', () => {
  it('waits for the discipline when the step is chosen first', () => {
    $('#complementary_exam_step_id').val('1').trigger('change');

    expect(window.jQuery.getJSON).not.toHaveBeenCalled();
  });

  it('fetches the settings when the discipline is chosen after the step', () => {
    $('#complementary_exam_step_id').val('1').trigger('change');
    $('#complementary_exam_discipline_id').val('100').trigger('change');

    expect(window.jQuery.getJSON).toHaveBeenCalledWith(
      '/complementary_exams/settings',
      { classroom_id: '10', discipline_id: '100', step_id: '1' }
    );
  });

  it('keeps only the response of the latest fetch', () => {
    $('#complementary_exam_step_id').val('1');
    $('#complementary_exam_discipline_id').val('100').trigger('change');
    $('#complementary_exam_step_id').val('2').trigger('change');

    const [stale, latest] = settingsRequests();
    latest.respond(settingsResponse('20'));
    stale.respond(settingsResponse('10'));

    expect($('#complementary_exam_complementary_exam_setting_id').val()).toBe('20');
  });
});
