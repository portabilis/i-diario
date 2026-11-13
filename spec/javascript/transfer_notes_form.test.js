/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/transfer_notes/form.js: cada troca de disciplina, etapa,
// data ou aluno recomeça a busca das notas do aluno e, enquanto ela não volta, outra troca pode
// começar. Respostas de buscas que já foram substituídas não podem acrescentar as avaliações na
// tabela "Notas de aluno na turma atual": a linha repetida vai no envio e o índice único do banco
// rejeita a gravação.

const fs = require('fs');
const path = require('path');

const VENDOR_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts');
const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/transfer_notes/form.js'
);

const scriptSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');

const EXISTING_PATH = '/existing';
const CURRENT_NOTES_PATH = '/current_notes';

const CURRENT_NOTES = {
  transfer_notes: [{ daily_note_id: 1 }, { daily_note_id: 2 }]
};

function loadIntoWindow(file) {
  window.eval(fs.readFileSync(file, 'utf-8'));
}

function formHtml() {
  return `
    <form id="new_transfer_note">
      <input id="transfer_note_classroom_id" type="hidden" value="10">
      <input id="transfer_note_discipline_id" type="hidden" value="20">
      <input id="transfer_note_step_id" type="hidden" value="30">
      <input id="transfer_note_recorded_at" type="text" value="10/03/2026">
      <input id="transfer_note_student_id" type="hidden" value="">
      <div id="transfer_note_already_exists_alert" style="display: none;">
        <span id="transfer_note_already_exists_message"></span>
      </div>
      <table>
        <tbody id="old-notes-rows"></tbody>
        <tfoot><td class="no_old_notes_found"></td></tfoot>
      </table>
      <button type="button" id="transfer_note_copy_notes"></button>
      <table>
        <tbody id="current-notes-rows"></tbody>
        <tfoot class="no_current_notes_found"><td></td></tfoot>
      </table>
    </form>
  `;
}

// O select2 real não roda no jsdom; o stub atende só as chamadas que a tela faz (ler o valor
// escolhido e recarregar as opções).
function stubPlugins() {
  const $ = window.jQuery;

  $.fn.select2 = function (option, value) {
    if (option === 'val' && value === undefined) return this.val();
    if (option === 'val') this.val(value);

    return this;
  };

  $.fn.inputmask = function () {
    return this;
  };
}

function stubGlobals() {
  window.FlashMessages = function () {
    this.error = jest.fn();
  };

  window.JST = {
    'templates/transfer_notes/current_notes_row': (note) =>
      `<tr data-daily-note-id="${note.daily_note_id}"></tr>`,
    'templates/transfer_notes/old_notes_row': () => '<tr></tr>'
  };

  window.Routes = {
    current_notes_transfer_notes_pt_br_path: () => CURRENT_NOTES_PATH,
    existing_transfer_note_transfer_notes_pt_br_path: () => EXISTING_PATH,
    old_notes_daily_note_students_pt_br_path: () => '/old_notes',
    students_pt_br_path: () => '/students',
    disciplines_pt_br_path: () => '/disciplines',
    find_step_number_by_classroom_transfer_notes_pt_br_path: () => '/find_step',
    edit_transfer_note_pt_br_path: (id) => `/edit/${id}`
  };
}

// Guarda as requisições em vez de enviá-las: o teste decide a ordem das respostas, que é o que
// reproduz duas buscas sobrepostas.
let requests = [];

function stubAjax() {
  const $ = window.jQuery;

  requests = [];

  $.ajax = function (options) {
    requests.push({ options, done: false });

    return $.Deferred().promise();
  };
}

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const $ = (selector) => window.jQuery(selector);

async function loadForm() {
  document.body.innerHTML = formHtml();
  stubGlobals();
  stubPlugins();
  stubAjax();
  window.eval(scriptSource);
  await flush();

  // o formulário começa sem aluno; a partir daqui a tela já responde à troca de aluno
  $('#transfer_note_student_id').val('40');
  requests = [];
}

function pendingRequests(url) {
  return requests.filter((request) => !request.done && request.options.url === url);
}

function respondTo(url, data) {
  const pending = pendingRequests(url);

  pending.forEach((request) => {
    request.done = true;
    request.options.success(data);
  });

  return pending.length;
}

beforeAll(async () => {
  loadIntoWindow(path.join(VENDOR_PATH, 'jquery.js'));
  loadIntoWindow(path.join(VENDOR_PATH, 'underscore.js'));

  // deixa o `ready` do jQuery resolver; a partir daqui os callbacks rodam na hora
  await flush();
});

describe('overlapping student notes refreshes', () => {
  beforeEach(() => loadForm());

  it('keeps a single set of rows when two refreshes overlap', () => {
    const $student = $('#transfer_note_student_id');

    $student.trigger('change');
    $student.trigger('change');

    expect(respondTo(EXISTING_PATH, { exists: false })).toBe(2);

    respondTo(CURRENT_NOTES_PATH, CURRENT_NOTES);

    expect($('#current-notes-rows tr').length).toBe(2);
  });

  it('ignores a current notes response from an older refresh', () => {
    const $student = $('#transfer_note_student_id');

    $student.trigger('change');
    expect(respondTo(EXISTING_PATH, { exists: false })).toBe(1);

    $student.trigger('change');
    expect(respondTo(EXISTING_PATH, { exists: false })).toBe(1);

    // a primeira resposta chega depois da segunda busca, mas pertence a uma busca já substituída
    respondTo(CURRENT_NOTES_PATH, CURRENT_NOTES);

    expect($('#current-notes-rows tr').length).toBe(2);
  });
});
