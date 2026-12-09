/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/partial_score_record_report/form.js: a troca de turma
// recarrega a lista de alunos pela action do próprio relatório.

const fs = require('fs');
const path = require('path');

const { loadVendorEnvironment } = require('./support/vendor_environment');
const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/partial_score_record_report/form.js'
);

const scriptSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');

let requests;
let flashMessages;

function formHtml() {
  return `
    <form>
      <input id="partial_score_record_report_form_unity_id" type="hidden" value="1">
      <input id="partial_score_record_report_form_classroom_id" type="hidden" value="10">
      <input id="partial_score_record_report_form_students_ids" type="hidden" value="">
      <input id="partial_score_record_report_form_school_calendar_year" type="hidden" value="2026">
      <div school-step-container>
        <input id="partial_score_record_report_form_school_calendar_step_id" type="hidden" value="">
      </div>
      <div class="hidden" classroom-step-container>
        <input id="partial_score_record_report_form_school_calendar_classroom_step_id" type="hidden" value="">
      </div>
    </form>
  `;
}

// O select2 real não roda no jsdom; o stub guarda as opções carregadas para o teste conferir.
function stubPlugins() {
  const $ = window.jQuery;

  $.fn.select2 = function (option) {
    if (option === 'val') return this.val();
    if (option && option.data) this.data('options', option.data);

    return this;
  };
}

function stubGlobals() {
  window.FlashMessages = function () {
    flashMessages = this;
    this.info = jest.fn();
    this.error = jest.fn();
  };

  const path = (name) => (params) => `/${name}?${window.jQuery.param(params || {})}`;

  window.Routes = {
    students_by_daily_note_pt_br_path: path('students_by_daily_note'),
    school_calendar_steps_pt_br_path: path('school_calendar_steps'),
    school_calendar_classroom_steps_pt_br_path: path('school_calendar_classroom_steps')
  };
}

function stubAjax() {
  const $ = window.jQuery;

  requests = [];

  $.ajax = function (options) {
    const deferred = $.Deferred();

    requests.push({ options: options, deferred: deferred });

    return deferred.promise();
  };
}

function respond(route, data) {
  const request = requests.find((candidate) => candidate.options.url.startsWith(`/${route}?`));

  request.options.success(data);
  request.deferred.resolve(data);
}

function failRequest(route) {
  const request = requests.find((candidate) => candidate.options.url.startsWith(`/${route}?`));

  request.options.error();
  request.deferred.reject();
}

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const $ = (selector) => window.jQuery(selector);

beforeAll(() => loadVendorEnvironment());

beforeEach(() => {
  document.body.innerHTML = formHtml();
  stubGlobals();
  stubPlugins();
  stubAjax();
  window.eval(scriptSource);
});

describe('classroom change', () => {
  it('fetches the students of the new classroom', () => {
    $('#partial_score_record_report_form_classroom_id').val('20').trigger('change');

    const studentsRequest = requests.find((request) => request.options.url.startsWith('/students_by_daily_note?'));

    expect(studentsRequest.options.url).toBe(
      '/students_by_daily_note?classroom_id=20&score_type=numeric&format=json'
    );
  });

  it('loads the students of the new classroom into the student field', async () => {
    $('#partial_score_record_report_form_classroom_id').val('20').trigger('change');
    respond('students_by_daily_note', {
      partial_score_record_report: [
        { id: 5, name: 'Ana' },
        { id: 6, name: 'Bruno' }
      ]
    });
    await flush();

    expect($('#partial_score_record_report_form_students_ids').data('options')).toEqual([
      { id: 5, text: 'Ana' },
      { id: 6, text: 'Bruno' }
    ]);
  });

  it('shows an error when the students request fails', async () => {
    $('#partial_score_record_report_form_classroom_id').val('20').trigger('change');
    failRequest('students_by_daily_note');
    await flush();

    expect(flashMessages.error).toHaveBeenCalledWith('Ocorreu um erro ao buscar os alunos!');
  });
});
