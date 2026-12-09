// Listas de habilidades das seções 4 e 5 do PEI (.iep-skill-list): adicionar ao pressionar
// Enter no campo abaixo da lista, editar pelo lápis (o texto volta ao campo e o Enter o grava no
// mesmo item) e remover pela lixeira: a do cocoon apaga o item; na seção 5, a da habilidade ainda
// planejada na seção 4 (.iep-skill-dismiss) só a dispensa, gravando dismissed=1 e escondendo a linha.
// Os handlers são delegados ao document porque as seções 4/5 são trocadas a cada rascunho salvo.
// Os eventos do cocoon disparados dentro da lista não chegam aos handlers delegados ao document
// da linha de componente (form.js), que trocariam o painel ativo. O handler global
// (cocoon-nested-inputs.js) está ligado direto no form e roda antes, no bubbling nativo; o
// fadeIn dele, disparado com o item ainda fora do DOM, grava um display inline (list-item ou
// table-row) que desfaz o flex do li: o after-insert daqui o apaga.
(function() {
  'use strict';

  var LIST = '.iep-skill-list';
  var ITEM = '.iep-skill-item';
  var EDITING = 'iep-skill-editing';
  var PENDING_TEXT = 'iepPendingSkill';

  function removed($item) {
    var destroy = $item.find('input[name$="[_destroy]"]').val();
    return destroy === '1' || destroy === 'true' || $item.find('.iep-skill-dismissed').val() === '1';
  }

  // Itens vivos: os que o cocoon ainda não removeu (persistido removido fica oculto com _destroy)
  // e os que não foram dispensados (seção 5: a lixeira da habilidade ainda planejada grava
  // dismissed=1 e esconde a linha, que continua no formulário).
  function liveItems($list) {
    return $list.find(ITEM).filter(function() { return !removed($(this)); });
  }

  // Texto "igual para o professor": sem diferença de maiúsculas, acentos e espaços repetidos. A
  // mesma régua da validação do servidor (IepSkillDescription).
  function normalized(text) {
    return $.trim(text).replace(/\s+/g, ' ').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  }

  // Já existe na lista outro item (fora o que está em edição) com o mesmo texto?
  function duplicated($list, text, $except) {
    var wanted = normalized(text);

    return liveItems($list).filter(function() {
      return !($except && $except.is(this)) && normalized($(this).find('.iep-skill-input').val()) === wanted;
    }).length > 0;
  }

  // Repetida não é descartada em silêncio: o texto fica no campo, com o aviso, até o usuário mudá-lo.
  function warnDuplicate($list, show) {
    $list.find('.iep-skill-add-warning').toggle(show);
  }

  function renumber($list) {
    liveItems($list).each(function(index) { $(this).find('.iep-skill-position').val(index + 1); });
  }

  // ---- Editar: o lápis tira o item da lista e devolve o texto ao campo de adição; o Enter grava
  // o texto no mesmo item (mesmo registro e posição) e o devolve à lista, como nas listas de
  // conteúdos do plano de ensino e do registro de conteúdo ----
  var EDITING_ITEM = 'iepEditingItem';

  function editingItem($list) {
    var $item = $list.data(EDITING_ITEM);
    return $item && $item.length ? $item : null;
  }

  function startEditing($item) {
    var $list = $item.closest(LIST);
    var $field = $list.find('.iep-skill-add');

    finishEditing($list, $field.val()); // outro item em edição volta para a lista com o texto atual
    $list.data(EDITING_ITEM, $item);
    $item.addClass(EDITING);
    $field.val($item.find('.iep-skill-input').val()).focus();
  }

  // Vazio volta ao texto anterior: habilidade sem descrição não existe (a lixeira é que remove).
  function finishEditing($list, text) {
    var $item = editingItem($list);
    if (!$item) { return false; }

    text = $.trim(text);
    if (text) {
      $item.find('.iep-skill-input').val(text);
      $item.find('.iep-skill-text').text(text);
    }
    $item.removeClass(EDITING);
    $list.removeData(EDITING_ITEM);

    return true;
  }

  $(document).on('click', LIST + ' .iep-skill-edit', function() {
    startEditing($(this).closest(ITEM));
  });

  // ---- Adicionar: Enter no campo abaixo da lista (ou gravar o item em edição) ----
  $(document).on('keydown', LIST + ' .iep-skill-add', function(event) {
    if (event.which !== 13) { return; }
    event.preventDefault(); // Enter não submete o formulário

    var $field = $(this);
    var $list = $field.closest(LIST);
    var text = $.trim($field.val());

    if (!text) {
      if (finishEditing($list, '')) { $field.val(''); } // vazio devolve o item com o texto anterior
      return;
    }
    if (duplicated($list, text, editingItem($list))) { warnDuplicate($list, true); return; }

    warnDuplicate($list, false);
    if (finishEditing($list, text)) { $field.val(''); return; }

    $list.data(PENDING_TEXT, text);
    $list.find('.iep-skill-add-line').first().trigger('click'); // cocoon insere o item
  });

  $(document).on('input', LIST + ' .iep-skill-add', function() {
    warnDuplicate($(this).closest(LIST), false);
  });

  $(document).on('cocoon:after-insert', LIST, function(event, insertedItem) {
    if (!insertedItem.is(ITEM)) { return; }
    event.stopPropagation();

    var $list = $(this);
    var text = $list.data(PENDING_TEXT) || '';

    $list.removeData(PENDING_TEXT);
    insertedItem.css('display', ''); // apaga o display inline que o fadeIn global gravou
    insertedItem.find('.iep-skill-input').val(text);
    insertedItem.find('.iep-skill-text').text(text);
    renumber($list);
    $list.find('.iep-skill-add').val('').focus();
  });

  $(document).on('cocoon:after-remove', LIST, function(event, removedItem) {
    if (!removedItem.is(ITEM)) { return; }
    event.stopPropagation();

    var $list = $(this);
    var $editing = editingItem($list);
    if ($editing && $editing.is(removedItem)) { $list.removeData(EDITING_ITEM); $list.find('.iep-skill-add').val(''); }
    renumber($list);
  });

  // ---- Dispensar (seção 5): lixeira da habilidade ainda planejada na seção 4 ----
  $(document).on('click', LIST + ' .iep-skill-dismiss', function() {
    var $item = $(this).closest(ITEM);
    var $list = $item.closest(LIST);

    if (editingItem($list) && editingItem($list).is($item)) { $list.removeData(EDITING_ITEM); $list.find('.iep-skill-add').val(''); }
    $item.find('.iep-skill-dismissed').val('1');
    $item.hide();
    renumber($list);
  });

  // ---- Classificar (seção 5): a situação escolhida tira a sinalização de pendente; clicar de novo
  // no rádio marcado desmarca (volta a pendente), o que o rádio nativo não permite ----
  function refreshPending($item) {
    var pending = $item.find('input[type="radio"]:checked').length === 0;

    $item.toggleClass('iep-skill-pending', pending).find('.iep-skill-badge-pending').toggle(pending);
  }

  // O usuário clica no label (o círculo); o input fica fora da tela. O estado anterior é lido no
  // mousedown, antes de o clique marcar o rádio.
  $(document).on('mousedown', LIST + ' label.iep-skill-status, ' + LIST + ' input[type="radio"]', function() {
    var $radio = this.tagName === 'LABEL' ? $(this).find('input[type="radio"]') : $(this);

    $radio.data('iepWasChecked', $radio.prop('checked'));
  });

  $(document).on('click', LIST + ' input[type="radio"]', function() {
    if (!$(this).data('iepWasChecked')) { return; }

    this.checked = false;
    $(this).removeData('iepWasChecked').trigger('change');
  });

  $(document).on('change', LIST + ' input[type="radio"]', function() {
    refreshPending($(this).closest(ITEM));
  });
})();
