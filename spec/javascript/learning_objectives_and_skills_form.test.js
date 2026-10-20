/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/learning_objectives_and_skills/form.js: a etapa
// escolhida decide qual bloco aparece e qual valor é descartado. A Educação Infantil mostra o
// campo de experiência e limpa o componente curricular e a unidade temática; o Ensino Fundamental
// e a EJA fazem o contrário; a etapa vazia deixa os dois blocos escondidos.

const fs = require('fs');
const path = require('path');

const VENDOR_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts');
const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/learning_objectives_and_skills/form.js'
);
const STEP_FIELDS_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/learning_objectives_and_skills/bncc_step_fields.js'
);

const formSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');
const stepFieldsSource = fs.readFileSync(STEP_FIELDS_PATH, 'utf-8');

let select2Calls;
let ajaxMock;

function loadIntoWindow(file) {
  window.eval(fs.readFileSync(file, 'utf-8'));
}

// O select2 real não roda no jsdom; o stub só cobre as chamadas que a tela faz. `data` com string
// vazia é o que o form.js usa para descartar a seleção, e o plugin real zera o valor no input.
function stubSelect2Plugin() {
  select2Calls = [];

  window.jQuery.fn.select2 = function () {
    const args = Array.prototype.slice.call(arguments);

    select2Calls.push({ id: this.attr('id'), args: args });

    if (args[0] === 'data') {
      this.val(args[1]);
    }

    return this;
  };
}

function stubGlobals() {
  ajaxMock = jest.fn();
  window.jQuery.ajax = ajaxMock;
  window.Routes = {
    fetch_grades_learning_objectives_and_skills_pt_br_path: () => '/fetch_grades'
  };
  window.flashMessages = { error: jest.fn() };
}

function formHtml(step) {
  return `
    <form>
      <input id="learning_objectives_and_skill_step" type="hidden" value="${step}">
      <input id="learning_objectives_and_skill_grades" type="hidden" value="1">
      <div class="only-child-school" style="display: none;">
        <input id="learning_objectives_and_skill_field_of_experience" type="hidden" value="campo">
      </div>
      <div class="only-elementary-school" style="display: none;">
        <input id="learning_objectives_and_skill_discipline" type="hidden" value="disciplina">
      </div>
      <div class="only-elementary-school" style="display: none;">
        <input id="learning_objectives_and_skill_thematic_unit" type="text" value="Tema inicial">
      </div>
    </form>
  `;
}

// O form.js registra o callback no DOMContentLoaded, que o jsdom já disparou quando o arquivo é
// avaliado. O spy segura o callback e evita deixar um listener preso ao documento a cada teste.
function runForm() {
  let listener = null;
  const spy = jest.spyOn(document, 'addEventListener').mockImplementation((type, handler) => {
    if (type === 'DOMContentLoaded') {
      listener = handler;
    }
  });

  window.eval(formSource);
  spy.mockRestore();
  listener();
}

function loadForm(step) {
  document.body.innerHTML = formHtml(step);
  stubSelect2Plugin();
  stubGlobals();
  runForm();
}

function isHidden(selector) {
  return document.querySelector(selector).style.display === 'none';
}

function clearingCallsFor(id) {
  return select2Calls.filter(
    (call) => call.id === id && call.args[0] === 'data' && call.args[1] === ''
  );
}

const $ = (selector) => window.jQuery(selector);

beforeAll(async () => {
  loadIntoWindow(path.join(VENDOR_PATH, 'jquery.js'));
  loadIntoWindow(path.join(VENDOR_PATH, 'underscore.js'));
  window.eval(stepFieldsSource);

  // deixa o `ready` do jQuery resolver; a partir daqui os callbacks rodam na hora
  await new Promise((resolve) => setTimeout(resolve, 0));
});

describe('a visibilidade dos blocos por etapa', () => {
  it('esconde os dois blocos quando a etapa está vazia', () => {
    loadForm('');

    expect(isHidden('.only-child-school')).toBe(true);
    expect(isHidden('.only-elementary-school')).toBe(true);
  });

  it('mostra só o campo de experiência na Educação Infantil', () => {
    loadForm('child_school');

    expect(isHidden('.only-child-school')).toBe(false);
    expect(isHidden('.only-elementary-school')).toBe(true);
  });

  it('mostra só o componente curricular no Ensino Fundamental', () => {
    loadForm('elementary_school');

    expect(isHidden('.only-elementary-school')).toBe(false);
    expect(isHidden('.only-child-school')).toBe(true);
  });

  it('mostra só o componente curricular na EJA', () => {
    loadForm('adult_and_youth_education');

    expect(isHidden('.only-elementary-school')).toBe(false);
    expect(isHidden('.only-child-school')).toBe(true);
  });
});

describe('a limpeza do valor incompatível', () => {
  it('não descarta nada quando a etapa está vazia', () => {
    loadForm('');

    expect(clearingCallsFor('learning_objectives_and_skill_discipline')).toHaveLength(0);
    expect(clearingCallsFor('learning_objectives_and_skill_field_of_experience')).toHaveLength(0);
  });

  it('descarta o componente curricular e a unidade temática na Educação Infantil', () => {
    loadForm('child_school');

    expect(clearingCallsFor('learning_objectives_and_skill_discipline')).toHaveLength(1);
    expect($('#learning_objectives_and_skill_discipline').val()).toBe('');
    expect($('#learning_objectives_and_skill_thematic_unit').val()).toBe('');
    expect(clearingCallsFor('learning_objectives_and_skill_field_of_experience')).toHaveLength(0);
  });

  it('descarta o campo de experiência no Ensino Fundamental', () => {
    loadForm('elementary_school');

    expect(clearingCallsFor('learning_objectives_and_skill_field_of_experience')).toHaveLength(1);
    expect($('#learning_objectives_and_skill_field_of_experience').val()).toBe('');
    expect(clearingCallsFor('learning_objectives_and_skill_discipline')).toHaveLength(0);
  });

  it('descarta o campo de experiência na EJA', () => {
    loadForm('adult_and_youth_education');

    expect(clearingCallsFor('learning_objectives_and_skill_field_of_experience')).toHaveLength(1);
    expect(clearingCallsFor('learning_objectives_and_skill_discipline')).toHaveLength(0);
  });
});

describe('a troca de etapa pelo formulário', () => {
  it('reorganiza os blocos e busca as séries da etapa nova', () => {
    loadForm('');

    expect(ajaxMock).not.toHaveBeenCalled();

    $('#learning_objectives_and_skill_step').val('child_school').trigger('change');

    expect(isHidden('.only-child-school')).toBe(false);
    expect(isHidden('.only-elementary-school')).toBe(true);
    expect(ajaxMock).toHaveBeenCalledTimes(1);
  });
});
