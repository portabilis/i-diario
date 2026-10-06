/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/individualized_educational_plans/skill_lists.js: as
// listas de habilidades das seções 4 e 5 do PEI (adicionar com Enter, editar pelo lápis,
// renumerar ao remover, tirar a sinalização de pendente ao classificar) e o isolamento dos
// eventos do cocoon dentro da lista. O cocoon não é carregado: a inserção e a remoção são
// simuladas como ele faz (item antes do pai do link, evento disparado no nó de inserção), com
// namespace próprio para o beforeEach não desligar os handlers do módulo testado.

const fs = require('fs');
const path = require('path');

const VENDOR_PATH = path.resolve(__dirname, '../../vendor/assets/javascripts');
const ASSETS_PATH = path.resolve(__dirname, '../../app/assets/javascripts');
const SOURCE = fs.readFileSync(path.join(ASSETS_PATH, 'views/individualized_educational_plans/skill_lists.js'), 'utf-8');

const LINE = 'individualized_educational_plan[iep_curricular_plannings_attributes][5]';
const SKILLS = `${LINE}[iep_planned_skills_attributes]`;

function loadIntoWindow(file) {
  window.eval(fs.readFileSync(file, 'utf-8'));
}

function skillItem(key, description, { persisted = true, pending = false, removable = true } = {}) {
  return `
    <li class="list-group-item active nested-fields iep-skill-item ${pending ? 'iep-skill-pending' : ''}">
      <input type="hidden" class="iep-skill-position" name="${SKILLS}[${key}][position]" value="">
      <span class="iep-skill-text">${description}</span>
      <input type="text" class="iep-skill-input" name="${SKILLS}[${key}][description]" value="${description}" style="display: none;">
      ${pending ? '<span class="label iep-skill-badge iep-skill-badge-pending">Pendente</span>' : ''}
      <label class="radio"><input type="radio" name="${SKILLS}[${key}][status]" value="acquired"><i></i></label>
      <span class="iep-skill-actions">
        <a href="javascript:void(0)" class="iep-skill-edit">editar</a>
        ${removable ? `<input type="hidden" name="${SKILLS}[${key}][_destroy]" value="false">
          <a class="remove_fields ${persisted ? 'existing' : 'dynamic'}" href="#">remover</a>` : ''}
      </span>
    </li>
  `;
}

function listHtml(items) {
  return `
    <form>
      <div class="iep-component-panels">
        <div class="iep-component-panel nested-fields" data-key="5">
          <div class="iep-skill-list" data-mode="planning">
            <ul class="list-group iep-skill-items">
              <li class="list-group-item iep-skill-empty" ${items.length ? 'style="display:none;"' : ''}>Nenhuma habilidade</li>
              ${items.join('')}
              <li class="hidden iep-skill-template"><a class="iep-skill-add-line" href="#">add</a></li>
            </ul>
            <input type="text" class="iep-skill-add">
          </div>
        </div>
      </div>
    </form>
  `;
}

let nextKey;

// O que o cocoon faz ao clicar no link: insere o item antes do pai do link e dispara o evento nele.
function stubCocoonInsert() {
  nextKey = 100;
  $(document).on('click.cocoonStub', '.iep-skill-add-line', function(event) {
    event.preventDefault();
    const $hidden = $(this).parent();
    const $item = $(skillItem(nextKey += 1, '', { persisted: false }));
    $hidden.before($item);
    $hidden.trigger('cocoon:before-insert', [$item]);
    $hidden.trigger('cocoon:after-insert', [$item]);
  });
  $(document).on('click.cocoonStub', '.remove_fields', function(event) {
    event.preventDefault();
    const $item = $(this).closest('.nested-fields');
    const $parent = $item.parent();
    if ($(this).is('.dynamic')) { $item.remove(); } else { $item.find('input[name$="[_destroy]"]').val('1'); $item.hide(); }
    $parent.trigger('cocoon:after-remove', [$item]);
  });
}

function pressEnter($element) {
  const event = $.Event('keydown', { which: 13 });
  $element.trigger(event);
  return event;
}

function items() {
  return $('.iep-skill-item').filter(function() {
    return $(this).find('input[name$="[_destroy]"]').val() !== '1';
  });
}

beforeAll(() => {
  loadIntoWindow(path.join(VENDOR_PATH, 'jquery.js'));
  window.eval(SOURCE);
});

beforeEach(() => {
  $(document).off('click.cocoonStub');
  document.body.innerHTML = listHtml([skillItem(1, 'Primeira'), skillItem(2, 'Segunda')]);
  stubCocoonInsert();
});

describe('adding a skill', () => {
  it('inserts the typed text as a new item at the end on Enter, numbering the positions and clearing the field', () => {
    const $field = $('.iep-skill-add').val('  Terceira  ');

    const event = pressEnter($field);

    expect(event.isDefaultPrevented()).toBe(true);
    expect(items().map(function() { return $(this).find('.iep-skill-text').text(); }).get())
      .toEqual(['Primeira', 'Segunda', 'Terceira']);
    expect($('.iep-skill-item').last().find('.iep-skill-input').val()).toBe('Terceira');
    expect(items().map(function() { return $(this).find('.iep-skill-position').val(); }).get()).toEqual(['1', '2', '3']);
    expect($field.val()).toBe('');
    expect($('.iep-skill-empty').css('display')).toBe('none');
  });

  it('ignores an empty text and a text already in the list', () => {
    pressEnter($('.iep-skill-add').val('   '));
    pressEnter($('.iep-skill-add').val('Segunda'));

    expect(items().length).toBe(2);
    expect($('.iep-skill-add').val()).toBe('');
  });

  // jsdom não calcula layout, então a visibilidade é lida pelo display inline que o jQuery grava.
  it('shows the empty message only while the list has no live item', () => {
    document.body.innerHTML = listHtml([]);
    expect($('.iep-skill-empty').css('display')).not.toBe('none');

    pressEnter($('.iep-skill-add').val('Única'));
    expect($('.iep-skill-empty').css('display')).toBe('none');

    $('.iep-skill-item .remove_fields').trigger('click');
    expect($('.iep-skill-empty').css('display')).not.toBe('none');
  });

  // O handler global do cocoon e o da linha de componente (form.js) não podem ver estes eventos.
  it('does not let the cocoon events of the list reach the component panels', () => {
    const seen = [];
    $(document).on('cocoon:before-insert cocoon:after-insert cocoon:after-remove', '.iep-component-panels', (event) => {
      seen.push(event.type);
    });

    pressEnter($('.iep-skill-add').val('Nova'));
    $('.iep-skill-item').last().find('.remove_fields').trigger('click');

    expect(seen).toEqual([]);
  });
});

describe('removing a skill', () => {
  it('renumbers the remaining positions, skipping the saved item hidden with _destroy', () => {
    $('.iep-skill-item').first().find('.remove_fields').trigger('click');

    expect(items().map(function() { return $(this).find('.iep-skill-text').text(); }).get()).toEqual(['Segunda']);
    expect(items().first().find('.iep-skill-position').val()).toBe('1');
    expect($('.iep-skill-item').first().find('input[name$="[_destroy]"]').val()).toBe('1');
  });
});

describe('editing a skill', () => {
  it('shows the field on the pencil and writes the new text back on Enter', () => {
    const $item = $('.iep-skill-item').first();

    $item.find('.iep-skill-edit').trigger('click');
    expect($item.find('.iep-skill-input').css('display')).not.toBe('none');
    expect($item.find('.iep-skill-text').css('display')).toBe('none');

    $item.find('.iep-skill-input').val(' Primeira editada ');
    const event = pressEnter($item.find('.iep-skill-input'));

    expect(event.isDefaultPrevented()).toBe(true);
    expect($item.find('.iep-skill-text').text()).toBe('Primeira editada');
    expect($item.find('.iep-skill-input').val()).toBe('Primeira editada');
    expect($item.find('.iep-skill-input').css('display')).toBe('none');
    expect($item.find('.iep-skill-text').css('display')).not.toBe('none');
  });

  it('restores the previous text when the field is left empty', () => {
    const $item = $('.iep-skill-item').first();

    $item.find('.iep-skill-edit').trigger('click');
    $item.find('.iep-skill-input').val('').trigger('blur');

    expect($item.find('.iep-skill-text').text()).toBe('Primeira');
    expect($item.find('.iep-skill-input').val()).toBe('Primeira');
  });
});

describe('classifying a skill (section 5)', () => {
  it('removes the pending badge when a status is chosen', () => {
    document.body.innerHTML = listHtml([skillItem(1, 'Pendente', { pending: true, removable: false })]);
    const $item = $('.iep-skill-item').first();

    $item.find('input[type="radio"]').prop('checked', true).trigger('change');

    expect($item.find('.iep-skill-badge-pending').length).toBe(0);
    expect($item.hasClass('iep-skill-pending')).toBe(false);
  });
});
