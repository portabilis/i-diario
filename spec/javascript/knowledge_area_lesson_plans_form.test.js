/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/knowledge_area_lesson_plans/form.js: a cópia do plano de
// ensino só sai da tela com turma, datas e áreas preenchidas, e a recusa do servidor aparece como
// mensagem em vez de sumir no silêncio.

const fs = require('fs');
const path = require('path');

const VENDOR_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts');
const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/knowledge_area_lesson_plans/form.js'
);

const scriptSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');

const REQUIRE_CLASSROOM_MESSAGE =
  'É necessário preenchimento da turma para realizar a cópia.';
const FALLBACK_ERROR_MESSAGE =
  'Ocorreu um erro ao copiar do plano de ensino.';

let messages;
let requests;

function formHtml(classroomId) {
  return `
    <form>
      <input id="knowledge_area_lesson_plan_lesson_plan_attributes_classroom_id"
             type="hidden" value="${classroomId}">
      <input id="knowledge_area_lesson_plan_knowledge_area_ids" type="hidden" value="1">
      <div class="control-group">
        <input id="knowledge_area_lesson_plan_lesson_plan_attributes_start_at"
               type="text" value="01/03/2026">
      </div>
      <div class="control-group">
        <input id="knowledge_area_lesson_plan_lesson_plan_attributes_end_at"
               type="text" value="31/03/2026">
      </div>
      <input id="knowledge_area_lesson_plan_lesson_plan_attributes_contents_tags" type="text">
      <input id="knowledge_area_lesson_plan_lesson_plan_attributes_objectives_tags" type="text">
      <a id="copy-from-teaching-plan-link" href="#">Copiar conteúdos</a>
      <a id="copy-from-objectives-teaching-plan-link" href="#">Copiar objetivos</a>
      <div id="lesson_plan_copy_from_teaching_plan_alert" style="display: none"></div>
      <div id="lesson_plan_copy_from_objectives_teaching_plan_alert" style="display: none"></div>
      <ul id="contents-list"></ul>
      <ul id="objectives-list"></ul>
    </form>
  `;
}

// O select2 e o maxlength reais não rodam no jsdom; o stub só cobre as chamadas que a tela faz.
function stubPlugins() {
  const $ = window.jQuery;

  $.fn.select2 = function () {
    return this;
  };
  $.fn.maxlength = function () {
    return this;
  };
}

function stubGlobals() {
  messages = [];

  window.FlashMessages = function () {
    this.error = (message) => messages.push(message);
    this.success = () => {};
    this.info = () => {};
  };

  window.Routes = {
    teaching_plan_contents_knowledge_area_lesson_plans_pt_br_path: () => '/contents',
    teaching_plan_objectives_knowledge_area_lesson_plans_pt_br_path: () => '/objectives'
  };

  window.JST = {};
  window.createSummerNote = () => {};
  window.initializeListEvents = () => {};
}

function stubAjax() {
  const $ = window.jQuery;

  requests = [];

  $.getJSON = jest.fn((url, params) => {
    const deferred = $.Deferred();

    requests.push({ url: url, params: params, deferred: deferred });

    return deferred.promise();
  });
}

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const $ = (selector) => window.jQuery(selector);

async function loadForm(classroomId) {
  document.body.innerHTML = formHtml(classroomId);
  stubGlobals();
  stubPlugins();
  stubAjax();
  window.eval(scriptSource);
  await flush();
}

beforeAll(async () => {
  window.eval(fs.readFileSync(path.join(VENDOR_PATH, 'jquery.js'), 'utf-8'));
  window.eval(fs.readFileSync(path.join(VENDOR_PATH, 'underscore.js'), 'utf-8'));

  // deixa o `ready` do jQuery resolver; a partir daqui os callbacks rodam na hora
  await flush();
});

describe('copy from teaching plan without a classroom', () => {
  beforeEach(() => loadForm(''));

  it('warns about the classroom and does not request the contents', () => {
    $('#copy-from-teaching-plan-link')[0].click();

    expect(messages).toEqual([REQUIRE_CLASSROOM_MESSAGE]);
    expect(window.jQuery.getJSON).not.toHaveBeenCalled();
  });

  it('warns about the classroom and does not request the objectives', () => {
    $('#copy-from-objectives-teaching-plan-link')[0].click();

    expect(messages).toEqual([REQUIRE_CLASSROOM_MESSAGE]);
    expect(window.jQuery.getJSON).not.toHaveBeenCalled();
  });
});

describe('copy from teaching plan with a classroom', () => {
  beforeEach(() => loadForm('10'));

  it('requests the contents of the selected classroom', () => {
    $('#copy-from-teaching-plan-link')[0].click();

    expect(window.jQuery.getJSON).toHaveBeenCalledTimes(1);
    expect(requests[0].params.classroom_id).toBe('10');
  });

  it('shows the message the server refused with', () => {
    $('#copy-from-teaching-plan-link')[0].click();

    requests[0].deferred.reject({ responseJSON: { error: REQUIRE_CLASSROOM_MESSAGE } });

    expect(messages).toEqual([REQUIRE_CLASSROOM_MESSAGE]);
  });

  it('shows a default message when the refusal has no message', () => {
    $('#copy-from-objectives-teaching-plan-link')[0].click();

    requests[0].deferred.reject({});

    expect(messages).toEqual([FALLBACK_ERROR_MESSAGE]);
  });

  it('fills the list when the server answers', () => {
    $('#copy-from-teaching-plan-link')[0].click();

    requests[0].deferred.resolve({ knowledge_area_lesson_plans: [] });

    expect(messages).toEqual([]);
  });
});
