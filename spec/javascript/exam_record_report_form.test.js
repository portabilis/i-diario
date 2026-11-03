/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/exam_record_report/form.js: a troca de escola e a troca
// de turma recarregam as listas pelas actions do próprio relatório, a disciplina só é
// pré-selecionada quando é a única da turma e a etapa fica em branco para o usuário escolher.

const fs = require('fs');
const path = require('path');

const { loadVendorEnvironment } = require('./support/vendor_environment');
const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/exam_record_report/form.js'
);

const scriptSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');

let requests;
let flashMessages;

function formHtml() {
  return `
    <form>
      <input id="exam_record_report_form_unity_id" type="hidden" value="1">
      <input id="exam_record_report_form_classroom_id" type="hidden" value="10">
      <input id="exam_record_report_form_discipline_id" type="hidden" value="100">
      <div class="hidden" classroom-step-container>
        <input id="exam_record_report_form_school_calendar_classroom_step_id" type="hidden" value="">
      </div>
      <div school-step-container>
        <input id="exam_record_report_form_school_calendar_step_id" type="hidden" value="">
      </div>
      <button id="send-form"></button>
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
    teacher_report_cards_pt_br_path: path('teacher_report_cards'),
    conceptual_exams_pt_br_path: path('conceptual_exams'),
    new_descriptive_exam_pt_br_path: path('new_descriptive_exam'),
    exam_record_report_classrooms_pt_br_path: path('exam_record_report_classrooms'),
    exam_record_report_disciplines_pt_br_path: path('exam_record_report_disciplines'),
    fetch_step_exam_record_report_pt_br_path: path('fetch_step_exam_record_report')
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

async function changeClassroom(disciplines, stepType = 'general') {
  $('#exam_record_report_form_classroom_id').val('20').trigger('change');
  respond('fetch_step_exam_record_report', {
    step_type: stepType,
    steps: [{ id: 1, description: '1º Bimestre' }]
  });
  await flush();
  respond('exam_record_report_disciplines', { disciplines: disciplines });
}

beforeAll(() => loadVendorEnvironment());

beforeEach(() => {
  document.body.innerHTML = formHtml();
  stubGlobals();
  stubPlugins();
  stubAjax();
  window.eval(scriptSource);
});

describe('classroom change', () => {
  it('fetches the disciplines from the report action', async () => {
    await changeClassroom([{ id: 200, name: 'Matemática', text: 'Matemática' }]);

    const disciplinesRequest = requests.find((request) => request.options.url.includes('disciplines'));

    expect(disciplinesRequest.options.url).toBe('/exam_record_report_disciplines?classroom_id=20&format=json');
  });

  it('selects the discipline when it is the only one', async () => {
    await changeClassroom([{ id: 200, name: 'Matemática', text: 'Matemática' }]);

    expect($('#exam_record_report_form_discipline_id').val()).toBe('200');
  });

  it('leaves the discipline blank when there is more than one', async () => {
    const disciplines = [
      { id: 200, name: 'Ciências', text: 'Ciências' },
      { id: 201, name: 'Matemática', text: 'Matemática' }
    ];

    await changeClassroom(disciplines);

    expect($('#exam_record_report_form_discipline_id').val()).toBe('');
    expect($('#exam_record_report_form_discipline_id').data('options')).toEqual(disciplines);
  });
});

describe('step on classroom change', () => {
  it('loads the steps of the new classroom and leaves the step blank', async () => {
    $('#exam_record_report_form_school_calendar_step_id').val('1');

    await changeClassroom([{ id: 200, name: 'Matemática', text: 'Matemática' }]);

    expect($('#exam_record_report_form_school_calendar_step_id').val()).toBe('');
    expect($('#exam_record_report_form_school_calendar_step_id').data('options')).toEqual([
      { id: 1, text: '1º Bimestre' }
    ]);
  });

  it('shows the classroom step field when the classroom has its own calendar', async () => {
    $('#exam_record_report_form_school_calendar_step_id').val('1');

    await changeClassroom([{ id: 200, name: 'Matemática', text: 'Matemática' }], 'classroom');

    expect($('#exam_record_report_form_school_calendar_classroom_step_id').val()).toBe('');
    expect($('#exam_record_report_form_school_calendar_classroom_step_id').data('options')).toEqual([
      { id: 1, text: '1º Bimestre' }
    ]);
    expect($('#exam_record_report_form_school_calendar_step_id').val()).toBe('');
    expect($('#exam_record_report_form_school_calendar_step_id').data('options')).toEqual([]);
    expect($('[classroom-step-container]').hasClass('hidden')).toBe(false);
    expect($('[school-step-container]').hasClass('hidden')).toBe(true);
  });

  it('shows the school step field when the classroom follows the school steps', async () => {
    $('[classroom-step-container]').removeClass('hidden');
    $('[school-step-container]').addClass('hidden');
    $('#exam_record_report_form_school_calendar_classroom_step_id').val('5');

    await changeClassroom([{ id: 200, name: 'Matemática', text: 'Matemática' }], 'general');

    expect($('#exam_record_report_form_school_calendar_step_id').data('options')).toEqual([
      { id: 1, text: '1º Bimestre' }
    ]);
    expect($('#exam_record_report_form_school_calendar_classroom_step_id').val()).toBe('');
    expect($('#exam_record_report_form_school_calendar_classroom_step_id').data('options')).toEqual([]);
    expect($('[school-step-container]').hasClass('hidden')).toBe(false);
    expect($('[classroom-step-container]').hasClass('hidden')).toBe(true);
  });
});

describe('classroom change when the step request fails', () => {
  it('fetches the disciplines without waiting for the steps', async () => {
    $('#exam_record_report_form_classroom_id').val('20').trigger('change');

    const disciplinesRequest = requests.find((request) => request.options.url.includes('disciplines'));

    expect(disciplinesRequest.options.url).toBe('/exam_record_report_disciplines?classroom_id=20&format=json');

    respond('exam_record_report_disciplines', {
      disciplines: [{ id: 200, name: 'Matemática', text: 'Matemática' }]
    });
    await flush();

    expect($('#exam_record_report_form_discipline_id').val()).toBe('200');
  });

  it('clears the previous step and shows the error when the step request fails', async () => {
    $('#exam_record_report_form_school_calendar_step_id').val('1');

    $('#exam_record_report_form_classroom_id').val('20').trigger('change');
    failRequest('fetch_step_exam_record_report');
    await flush();

    expect($('#exam_record_report_form_school_calendar_step_id').val()).toBe('');
    expect($('#exam_record_report_form_school_calendar_classroom_step_id').val()).toBe('');
    expect(flashMessages.error).toHaveBeenCalledWith('Ocorreu um erro ao buscar a etapa da turma.');
    expect(requests.some((request) => request.options.url.includes('disciplines'))).toBe(true);
  });

  it('treats a step response without the steps list as an error', async () => {
    $('#exam_record_report_form_school_calendar_step_id').val('1');

    $('#exam_record_report_form_classroom_id').val('20').trigger('change');
    expect(() => {
      respond('fetch_step_exam_record_report', [{ id: 1, description: '1º Bimestre' }]);
    }).not.toThrow();
    await flush();

    expect($('#exam_record_report_form_school_calendar_step_id').val()).toBe('');
    expect(flashMessages.error).toHaveBeenCalledWith('Ocorreu um erro ao buscar a etapa da turma.');
  });

  it('logs the step response that does not have the steps list', async () => {
    const consoleError = jest.spyOn(window.console, 'error').mockImplementation(() => {});

    $('#exam_record_report_form_classroom_id').val('20').trigger('change');
    respond('fetch_step_exam_record_report', [{ id: 1, description: '1º Bimestre' }]);
    await flush();

    expect(consoleError).toHaveBeenCalled();

    consoleError.mockRestore();
  });

  it('requests the steps and the disciplines as JSON', () => {
    $('#exam_record_report_form_classroom_id').val('20').trigger('change');

    const stepsRequest = requests.find((request) => request.options.url.includes('fetch_step'));
    const disciplinesRequest = requests.find((request) => request.options.url.includes('disciplines'));

    expect(stepsRequest.options.dataType).toBe('json');
    expect(disciplinesRequest.options.dataType).toBe('json');
  });
});

describe('unity change', () => {
  it('loads only the classrooms returned by the report action', () => {
    const classrooms = [{ id: 30, name: '5º ANO A', text: '5º ANO A' }];

    $('#exam_record_report_form_unity_id').val('2').trigger('change');
    respond('exam_record_report_classrooms', { classrooms: classrooms });

    expect($('#exam_record_report_form_classroom_id').data('options')).toEqual(classrooms);
  });
});
