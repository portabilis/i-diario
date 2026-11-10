/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/learning_objectives_and_skills/index.js.
//
// A listagem tem dois filtros exclusivos por etapa: componente curricular (Ensino Fundamental e
// EJA) e campo de experiência (Educação Infantil). A regra que liga etapa e filtro vem do
// bncc_step_fields.js, carregado antes do index.js; o arquivo esconde o filtro incompatível e
// descarta o valor dele antes de o index.js global serializar o formulário.

const fs = require('fs');
const path = require('path');

const VENDOR_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts');
const STEP_FIELDS_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/learning_objectives_and_skills/bncc_step_fields.js'
);
const PAGE_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/learning_objectives_and_skills/index.js'
);

const stepFieldsSource = fs.readFileSync(STEP_FIELDS_PATH, 'utf-8');
const pageSource = fs.readFileSync(PAGE_PATH, 'utf-8');

let select2Calls;

function stubSelect2Plugin() {
  select2Calls = [];

  window.jQuery.fn.select2 = function () {
    const args = Array.prototype.slice.call(arguments);

    select2Calls.push({ id: this.attr('id'), args: args });

    // o plugin real escreve o valor no input: é ele que o index.js global serializa
    if (args[0] === 'val') {
      this.val(args[1]);
    }

    return this;
  };
}

function htmlWithStep(step) {
  return `
    <form class="filterable_search_form">
      <input id="filter_by_step" class="select2" type="hidden" value="${step}">
      <div class="discipline-filter">
        <input id="filter_by_discipline" class="select2" type="hidden" value="computing">
      </div>
      <div class="field-of-experience-filter">
        <input id="filter_by_field_of_experience" class="select2" type="hidden" value="computing">
      </div>
    </form>
  `;
}

async function setup(step) {
  document.body.innerHTML = htmlWithStep(step);
  stubSelect2Plugin();
  window.eval(pageSource);

  // o arquivo roda no ready do jQuery, que é agendado quando o documento já carregou
  await new Promise((resolve) => setTimeout(resolve, 0));
}

function isHidden(selector) {
  return document.querySelector(selector).style.display === 'none';
}

function valCallsFor(id) {
  return select2Calls.filter((call) => call.id === id && call.args[0] === 'val');
}

beforeAll(() => {
  window.eval(fs.readFileSync(path.join(VENDOR_PATH, 'jquery.js'), 'utf-8'));
  window.eval(stepFieldsSource);
});

describe('a visibilidade dos filtros por etapa', () => {
  it('mostra os dois filtros quando a etapa está vazia', async () => {
    await setup('');

    expect(isHidden('.discipline-filter')).toBe(false);
    expect(isHidden('.field-of-experience-filter')).toBe(false);
  });

  it('mostra só o campo de experiência na Educação Infantil', async () => {
    await setup('child_school');

    expect(isHidden('.discipline-filter')).toBe(true);
    expect(isHidden('.field-of-experience-filter')).toBe(false);
  });

  it('mostra só o componente curricular no Ensino Fundamental', async () => {
    await setup('elementary_school');

    expect(isHidden('.discipline-filter')).toBe(false);
    expect(isHidden('.field-of-experience-filter')).toBe(true);
  });

  it('mostra só o componente curricular na EJA', async () => {
    await setup('adult_and_youth_education');

    expect(isHidden('.discipline-filter')).toBe(false);
    expect(isHidden('.field-of-experience-filter')).toBe(true);
  });
});

describe('a limpeza do filtro incompatível', () => {
  it('descarta o componente curricular ao selecionar a Educação Infantil', async () => {
    await setup('');

    window.jQuery('#filter_by_step').trigger({ type: 'select2-selecting', val: 'child_school' });

    expect(valCallsFor('filter_by_discipline')).toHaveLength(1);
    expect(valCallsFor('filter_by_field_of_experience')).toHaveLength(0);
    expect(window.jQuery('#filter_by_discipline').val()).toBe('');
  });

  it('descarta o campo de experiência ao selecionar o Ensino Fundamental', async () => {
    await setup('');

    window.jQuery('#filter_by_step').trigger({ type: 'select2-selecting', val: 'elementary_school' });

    expect(valCallsFor('filter_by_field_of_experience')).toHaveLength(1);
    expect(valCallsFor('filter_by_discipline')).toHaveLength(0);
  });

  it('descarta o campo de experiência ao selecionar a EJA', async () => {
    await setup('');

    window.jQuery('#filter_by_step').trigger({ type: 'select2-selecting', val: 'adult_and_youth_education' });

    expect(valCallsFor('filter_by_field_of_experience')).toHaveLength(1);
  });

  // "empty" é o valor da linha em branco do select2, que não corresponde a nenhuma etapa
  it('não descarta nada quando a etapa é limpa', async () => {
    await setup('child_school');

    window.jQuery('#filter_by_step').trigger({ type: 'select2-selecting', val: 'empty' });

    expect(valCallsFor('filter_by_discipline')).toHaveLength(0);
    expect(valCallsFor('filter_by_field_of_experience')).toHaveLength(0);
  });
});

describe('a troca de etapa pela lista', () => {
  it('reorganiza os filtros a cada mudança', async () => {
    await setup('');

    const $step = window.jQuery('#filter_by_step');

    $step.val('elementary_school').trigger('change');
    expect(isHidden('.field-of-experience-filter')).toBe(true);
    expect(isHidden('.discipline-filter')).toBe(false);

    $step.val('').trigger('change');
    expect(isHidden('.field-of-experience-filter')).toBe(false);
    expect(isHidden('.discipline-filter')).toBe(false);
  });
});
