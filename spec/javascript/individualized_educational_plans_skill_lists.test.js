/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/individualized_educational_plans/skill_lists.js: as
// listas de habilidades das seções 4 e 5 do PEI (adicionar com Enter, editar pelo lápis e Enter,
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

function skillItem(key, description, { persisted = true, pending = false, removable = true, dismissable = false } = {}) {
  return `
    <li class="list-group-item active nested-fields iep-skill-item ${pending ? 'iep-skill-pending' : ''}">
      <input type="hidden" class="iep-skill-position" name="${SKILLS}[${key}][position]" value="">
      <span class="iep-skill-text">${description}</span>
      <input type="text" class="iep-skill-input" name="${SKILLS}[${key}][description]" value="${description}" style="display: none;">
      <span class="label iep-skill-badge iep-skill-badge-pending" ${pending ? '' : 'style="display: none;"'}>Pendente</span>
      <input type="hidden" name="${SKILLS}[${key}][status]" value="">
      <label class="radio iep-skill-status"><input type="radio" name="${SKILLS}[${key}][status]" value="acquired"><i></i></label>
      <label class="radio iep-skill-status"><input type="radio" name="${SKILLS}[${key}][status]" value="in_progress"><i></i></label>
      <span class="iep-skill-actions">
        <a href="javascript:void(0)" class="iep-skill-edit">editar</a>
        ${dismissable ? `<input type="hidden" class="iep-skill-dismissed" name="${SKILLS}[${key}][dismissed]" value="0">
          <a class="iep-skill-dismiss" href="javascript:void(0)">dispensar</a>` : ''}
        ${removable && !dismissable ? `<input type="hidden" name="${SKILLS}[${key}][_destroy]" value="false">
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
              ${items.join('')}
              <li class="hidden iep-skill-template"><a class="iep-skill-add-line" href="#">add</a></li>
            </ul>
            <input type="text" class="iep-skill-add">
            <span class="iep-skill-add-warning" style="display: none;">Esta habilidade já está na lista.</span>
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
    $item.css('display', 'list-item'); // o que o fadeIn do handler global deixa no item
    $hidden.before($item);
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
    return $(this).find('input[name$="[_destroy]"]').val() !== '1' && $(this).find('.iep-skill-dismissed').val() !== '1';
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

    // O fadeIn global grava display inline no item inserido fora do DOM; a lista o apaga.
    expect($('.iep-skill-item').last().attr('style') || '').not.toMatch(/display/);

    expect(event.isDefaultPrevented()).toBe(true);
    expect(items().map(function() { return $(this).find('.iep-skill-text').text(); }).get())
      .toEqual(['Primeira', 'Segunda', 'Terceira']);
    expect($('.iep-skill-item').last().find('.iep-skill-input').val()).toBe('Terceira');
    expect(items().map(function() { return $(this).find('.iep-skill-position').val(); }).get()).toEqual(['1', '2', '3']);
    expect($field.val()).toBe('');
  });

  it('ignores an empty text', () => {
    pressEnter($('.iep-skill-add').val('   '));

    expect(items().length).toBe(2);
    expect($('.iep-skill-add-warning').css('display')).toBe('none');
  });

  // Repetida é comparada sem maiúsculas, acentos e espaços repetidos, e não é descartada em
  // silêncio: o texto fica no campo com o aviso, que some quando o usuário volta a digitar.
  it('refuses a text already in the list, ignoring case, accents and spaces, keeping it with a warning', () => {
    const $field = $('.iep-skill-add');

    ['Segunda', ' SEGUNDA ', 'ségunda', 'Primeira   '].forEach((text) => {
      pressEnter($field.val(text));

      expect(items().length).toBe(2);
      expect($field.val()).toBe(text);
      expect($('.iep-skill-add-warning').css('display')).not.toBe('none');
    });

    $field.val('Terceira').trigger('input');
    expect($('.iep-skill-add-warning').css('display')).toBe('none');

    pressEnter($field);
    expect(items().length).toBe(3);
  });

  // O handler da linha de componente (form.js), delegado ao document, não pode ver estes eventos.
  it('does not let the cocoon events of the list reach the component panels', () => {
    const seen = [];
    $(document).on('cocoon:after-insert cocoon:after-remove', '.iep-component-panels', (event) => {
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
  // Mesmo fluxo das listas de conteúdos: o lápis devolve o texto ao campo de adição e esconde o
  // item; o Enter grava o texto no MESMO item (registro e posição mantidos) e o mostra de novo.
  it('moves the text to the add field on the pencil and writes it back to the same item on Enter', () => {
    const $item = $('.iep-skill-item').first();
    const $field = $('.iep-skill-add');

    $item.find('.iep-skill-edit').trigger('click');
    expect($field.val()).toBe('Primeira');
    expect($item.hasClass('iep-skill-editing')).toBe(true);

    $field.val(' Primeira editada ');
    const event = pressEnter($field);

    expect(event.isDefaultPrevented()).toBe(true);
    expect($item.find('.iep-skill-text').text()).toBe('Primeira editada');
    expect($item.find('.iep-skill-input').val()).toBe('Primeira editada');
    expect($item.hasClass('iep-skill-editing')).toBe(false);
    expect($field.val()).toBe('');
    expect(items().map(function() { return $(this).find('.iep-skill-text').text(); }).get())
      .toEqual(['Primeira editada', 'Segunda']);
  });

  it('refuses the text of another item while editing and keeps the item in edition', () => {
    const $item = $('.iep-skill-item').first();
    const $field = $('.iep-skill-add');

    $item.find('.iep-skill-edit').trigger('click');
    pressEnter($field.val('segunda'));

    expect($field.val()).toBe('segunda');
    expect($('.iep-skill-add-warning').css('display')).not.toBe('none');
    expect($item.hasClass('iep-skill-editing')).toBe(true);
    expect($item.find('.iep-skill-input').val()).toBe('Primeira');

    // O próprio texto do item em edição não conta como repetido.
    pressEnter($field.val('PRIMEIRA'));
    expect($item.hasClass('iep-skill-editing')).toBe(false);
    expect($item.find('.iep-skill-text').text()).toBe('PRIMEIRA');
  });

  it('restores the previous text when the field is confirmed empty', () => {
    const $item = $('.iep-skill-item').first();
    const $field = $('.iep-skill-add');

    $item.find('.iep-skill-edit').trigger('click');
    pressEnter($field.val(''));

    expect($item.find('.iep-skill-text').text()).toBe('Primeira');
    expect($item.hasClass('iep-skill-editing')).toBe(false);
  });

  it('gives the item being edited back to the list when another pencil is clicked', () => {
    const $first = $('.iep-skill-item').first();
    const $second = $('.iep-skill-item').last();
    const $field = $('.iep-skill-add');

    $first.find('.iep-skill-edit').trigger('click');
    $field.val('Primeira mudada');
    $second.find('.iep-skill-edit').trigger('click');

    expect($first.hasClass('iep-skill-editing')).toBe(false);
    expect($first.find('.iep-skill-text').text()).toBe('Primeira mudada');
    expect($field.val()).toBe('Segunda');
    expect($second.hasClass('iep-skill-editing')).toBe(true);
  });

  it('clears the edit when the item being edited is removed', () => {
    const $item = $('.iep-skill-item').last();
    const $field = $('.iep-skill-add');

    $item.find('.iep-skill-edit').trigger('click');
    $item.find('.remove_fields').trigger('click');
    pressEnter($field.val('Nova depois da remoção'));

    expect(items().map(function() { return $(this).find('.iep-skill-text').text(); }).get())
      .toEqual(['Primeira', 'Nova depois da remoção']);
  });
});

describe('dismissing a planned skill (section 5)', () => {
  // A lixeira da habilidade ainda planejada grava dismissed=1 e esconde a linha, que continua no
  // formulário; a posição das demais é renumerada.
  it('marks the hidden flag, hides the row and renumbers the others', () => {
    document.body.innerHTML = listHtml([skillItem(1, 'Planejada', { dismissable: true }), skillItem(2, 'Extra')]);
    const $item = $('.iep-skill-item').first();

    $item.find('.iep-skill-dismiss').trigger('click');

    expect($item.find('.iep-skill-dismissed').val()).toBe('1');
    expect($item.css('display')).toBe('none');
    expect($item.find('input[name$="[description]"]').length).toBe(1);
    expect(items().map(function() { return $(this).find('.iep-skill-position').val(); }).get()).toEqual(['1']);
  });

  it('clears the edit in progress when the item being edited is dismissed', () => {
    document.body.innerHTML = listHtml([skillItem(1, 'Planejada', { dismissable: true })]);
    const $item = $('.iep-skill-item').first();
    const $field = $('.iep-skill-add');

    $item.find('.iep-skill-edit').trigger('click');
    $item.find('.iep-skill-dismiss').trigger('click');
    pressEnter($field.val('Nova'));

    expect($field.val()).toBe('');
    expect(items().map(function() { return $(this).find('.iep-skill-text').text(); }).get()).toEqual(['Nova']);
  });
});

describe('classifying a skill (section 5)', () => {
  it('hides the pending badge when a status is chosen', () => {
    document.body.innerHTML = listHtml([skillItem(1, 'Pendente', { pending: true, removable: false })]);
    const $item = $('.iep-skill-item').first();

    $item.find('input[type="radio"][value="acquired"]').prop('checked', true).trigger('change');

    expect($item.find('.iep-skill-badge-pending').css('display')).toBe('none');
    expect($item.hasClass('iep-skill-pending')).toBe(false);
  });

  // O rádio nativo não desmarca: o segundo clique no rádio marcado volta a habilidade a pendente.
  // Eventos nativos: o navegador marca o rádio antes de disparar o click (ativação prévia), e é
  // esse estado que o handler desfaz; o trigger do jQuery faria a ação nativa só depois.
  // O clique real é no label (o círculo): o mousedown chega nele e o click é repassado ao input.
  const userClick = (radio) => {
    radio.closest('label').dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
    radio.dispatchEvent(new MouseEvent('click', { bubbles: true }));
  };

  it('unchecks a checked radio on a second click and shows the pending badge again', () => {
    document.body.innerHTML = listHtml([skillItem(1, 'Pendente', { pending: true, removable: false })]);
    const $item = $('.iep-skill-item').first();
    const $radio = $item.find('input[type="radio"][value="acquired"]');

    userClick($radio[0]);
    expect($radio.prop('checked')).toBe(true);
    expect($item.find('.iep-skill-badge-pending').css('display')).toBe('none');

    userClick($radio[0]);

    expect($radio.prop('checked')).toBe(false);
    expect($item.find('.iep-skill-badge-pending').css('display')).not.toBe('none');
    expect($item.hasClass('iep-skill-pending')).toBe(true);
  });
});
