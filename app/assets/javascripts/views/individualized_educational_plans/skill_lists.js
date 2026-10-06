// Listas de habilidades das seções 4 e 5 do PEI (.iep-skill-list): adicionar ao pressionar
// Enter no campo abaixo da lista, editar o texto pelo lápis e remover pela lixeira do cocoon.
// Os handlers são delegados ao document porque as seções 4/5 são trocadas a cada rascunho salvo.
// Os eventos do cocoon disparados dentro da lista não sobem: o handler global
// (cocoon-nested-inputs.js) esconderia mensagens de "nenhum item" de outras telas,
// reinicializaria todos os select2 da página e quebraria o layout do item com o fadeIn, e o da
// linha de componente (form.js) trocaria o painel ativo.
(function() {
  'use strict';

  var LIST = '.iep-skill-list';
  var ITEM = '.iep-skill-item';
  var EDITING = 'iep-skill-editing';
  var PENDING_TEXT = 'iepPendingSkill';

  function removed($item) {
    var destroy = $item.find('input[name$="[_destroy]"]').val();
    return destroy === '1' || destroy === 'true';
  }

  // Itens vivos: os que o cocoon ainda não removeu (persistido removido fica oculto com _destroy).
  function liveItems($list) {
    return $list.find(ITEM).filter(function() { return !removed($(this)); });
  }

  function descriptions($list) {
    return liveItems($list).map(function() { return $.trim($(this).find('.iep-skill-input').val()); }).get();
  }

  function renumber($list) {
    liveItems($list).each(function(index) { $(this).find('.iep-skill-position').val(index + 1); });
  }

  function toggleEmptyMessage($list) {
    $list.find('.iep-skill-empty').toggle(liveItems($list).length === 0);
  }

  function refresh($list) {
    renumber($list);
    toggleEmptyMessage($list);
  }

  // ---- Adicionar: Enter no campo abaixo da lista ----
  $(document).on('keydown', LIST + ' .iep-skill-add', function(event) {
    if (event.which !== 13) { return; }
    event.preventDefault(); // Enter não submete o formulário

    var $field = $(this);
    var $list = $field.closest(LIST);
    var text = $.trim($field.val());

    if (!text) { return; }
    if (descriptions($list).indexOf(text) !== -1) { $field.val(''); return; } // já está na lista

    $list.data(PENDING_TEXT, text);
    $list.find('.iep-skill-add-line').first().trigger('click'); // cocoon insere o item
  });

  // Sem o fadeIn do handler global: ele grava display:block inline no item e desfaz o flex do li.
  $(document).on('cocoon:before-insert', LIST, function(event, insertedItem) {
    if (!insertedItem.is(ITEM)) { return; }
    event.stopPropagation();
  });

  $(document).on('cocoon:after-insert', LIST, function(event, insertedItem) {
    if (!insertedItem.is(ITEM)) { return; }
    event.stopPropagation();

    var $list = $(this);
    var text = $list.data(PENDING_TEXT) || '';

    $list.removeData(PENDING_TEXT);
    insertedItem.find('.iep-skill-input').val(text);
    insertedItem.find('.iep-skill-text').text(text);
    refresh($list);
    $list.find('.iep-skill-add').val('').focus();
  });

  $(document).on('cocoon:after-remove', LIST, function(event, removedItem) {
    if (!removedItem.is(ITEM)) { return; }
    event.stopPropagation();

    refresh($(this));
  });

  // ---- Classificar (seção 5): a situação escolhida tira a sinalização de pendente ----
  $(document).on('change', LIST + ' input[type="radio"]', function() {
    $(this).closest(ITEM).removeClass('iep-skill-pending').find('.iep-skill-badge-pending').remove();
  });

  // ---- Editar: o lápis troca o texto pelo campo; Enter ou sair do campo grava ----
  function startEditing($item) {
    $item.addClass(EDITING).find('.iep-skill-text').hide();
    $item.find('.iep-skill-input').show().focus();
  }

  function finishEditing($item) {
    var $input = $item.find('.iep-skill-input');
    var $text = $item.find('.iep-skill-text');
    var value = $.trim($input.val());

    if (!$item.hasClass(EDITING)) { return; }

    // Vazio volta ao texto anterior: habilidade sem descrição não existe (a lixeira é que remove).
    if (value) { $text.text(value); } else { value = $text.text(); }
    $input.val(value).hide();
    $text.show();
    $item.removeClass(EDITING);
  }

  $(document).on('click', LIST + ' .iep-skill-edit', function() {
    startEditing($(this).closest(ITEM));
  });

  $(document).on('keydown', LIST + ' .iep-skill-input', function(event) {
    if (event.which !== 13) { return; }
    event.preventDefault();
    finishEditing($(this).closest(ITEM));
  });

  $(document).on('blur', LIST + ' .iep-skill-input', function() {
    finishEditing($(this).closest(ITEM));
  });
})();
