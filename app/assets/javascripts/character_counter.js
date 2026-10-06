// Contador de caracteres para campos com limite de tamanho.
//
// Ativa em qualquer input ou textarea com `data-character-limit="80"`. O limite é de validação, não
// de bloqueio: o campo aceita o texto inteiro (digitado ou colado) e o contador mostra quanto ele
// excede, para o usuário decidir o que cortar. O `maxlength` do HTML não deve ser usado junto,
// porque o navegador corta o texto colado sem avisar. Quem bloqueia o salvamento é a validação do
// servidor.
//
// `data-character-limit-allow-saved-value="true"` indica que o valor renderizado já está gravado e
// é aceito como está, mesmo acima do limite: enquanto ele não for alterado, o contador fica neutro.
(function() {
  'use strict';

  var ANNOUNCEMENT_DELAY = 1000;
  var READY_ATTRIBUTE = 'data-character-counter-ready';

  // Conta como o servidor recebe o texto: um par substituto (emoji) é um caractere só, e a quebra de
  // linha de textarea chega como \r\n, dois caracteres.
  function countCharacters(value) {
    return value
      .replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, '_')
      .replace(/\r?\n/g, '__')
      .length;
  }

  function pluralizeCharacters(count) {
    return count + (count === 1 ? ' caractere' : ' caracteres');
  }

  function counterText(length, limit) {
    return length + '/' + limit;
  }

  function overLimitMessage(fieldName, limit, excess) {
    return fieldName + ' deve ter no máximo ' + pluralizeCharacters(limit) +
      '. Você excedeu ' + pluralizeCharacters(excess) + '.';
  }

  function remainingMessage(limit, length) {
    return 'Você pode digitar mais ' + pluralizeCharacters(limit - length) + '.';
  }

  function counterState(options) {
    var length = countCharacters(options.value);
    var excess = length - options.limit;
    var keepsSavedValue = options.allowSavedValue && options.value === options.savedValue;

    return {
      length: length,
      excess: excess,
      overLimit: excess > 0 && !keepsSavedValue
    };
  }

  // O nome do campo vem do label, sem o asterisco de obrigatório.
  function fieldName(field) {
    var label = field.id && document.querySelector('label[for="' + field.id + '"]');
    if (!label) return 'O campo';

    var clone = label.cloneNode(true);
    Array.prototype.forEach.call(clone.querySelectorAll('abbr'), function(abbr) {
      abbr.parentNode.removeChild(abbr);
    });

    return clone.textContent.trim() || 'O campo';
  }

  function element(tag, className, id) {
    var node = document.createElement(tag);
    node.className = className;
    if (id) node.id = id;
    return node;
  }

  function setup(field) {
    if (field.hasAttribute(READY_ATTRIBUTE)) return;
    field.setAttribute(READY_ATTRIBUTE, 'true');

    var limit = parseInt(field.getAttribute('data-character-limit'), 10);
    if (!(limit > 0)) return;

    var allowSavedValue = field.getAttribute('data-character-limit-allow-saved-value') === 'true';
    var savedValue = field.value;
    var name = fieldName(field);
    var baseId = field.id || ('character-counter-' + Math.random().toString(36).slice(2));

    // O contador e a mensagem visíveis ficam fora da árvore de acessibilidade; o leitor de tela
    // recebe o mesmo conteúdo pela região `aria-live`, anunciada só depois de uma pausa na
    // digitação para não ler cada tecla.
    var counter = element('div', 'character-counter');
    var message = element('div', 'character-counter-message');
    var status = element('div', 'sr-only', baseId + '-character-counter-status');

    counter.setAttribute('aria-hidden', 'true');
    message.setAttribute('aria-hidden', 'true');
    status.setAttribute('aria-live', 'polite');

    var describedBy = field.getAttribute('aria-describedby');
    field.setAttribute('aria-describedby', (describedBy ? describedBy + ' ' : '') + status.id);

    var anchor = field.nextSibling;
    [counter, message, status].forEach(function(node) {
      field.parentNode.insertBefore(node, anchor);
    });

    var announcementTimer = null;

    function statusText(state) {
      if (state.overLimit) return overLimitMessage(name, limit, state.excess);
      if (state.excess > 0) return counterText(state.length, limit);
      return remainingMessage(limit, state.length);
    }

    function render(announce) {
      var state = counterState({
        value: field.value,
        limit: limit,
        allowSavedValue: allowSavedValue,
        savedValue: savedValue
      });

      counter.textContent = counterText(state.length, limit);
      counter.classList.toggle('character-counter-over', state.overLimit);
      message.textContent = state.overLimit ? overLimitMessage(name, limit, state.excess) : '';
      message.hidden = !state.overLimit;
      field.classList.toggle('character-counter-field-over', state.overLimit);

      if (state.overLimit) {
        field.setAttribute('aria-invalid', 'true');
      } else {
        field.removeAttribute('aria-invalid');
      }

      clearTimeout(announcementTimer);
      if (!announce) {
        status.textContent = statusText(state);
        return;
      }

      announcementTimer = setTimeout(function() {
        status.textContent = statusText(state);
      }, ANNOUNCEMENT_DELAY);
    }

    // `input` cobre digitação, colagem, arrastar e soltar e recorte; `change` cobre o valor trocado
    // por script que dispara o evento.
    field.addEventListener('input', function() { render(true); });
    field.addEventListener('change', function() { render(true); });

    render(false);
  }

  function init(root) {
    var scope = root || document;
    Array.prototype.forEach.call(scope.querySelectorAll('[data-character-limit]'), setup);
  }

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
      countCharacters: countCharacters,
      counterState: counterState,
      overLimitMessage: overLimitMessage,
      init: init
    };
  }

  if (typeof window !== 'undefined') {
    window.CharacterCounter = { init: init };

    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', function() { init(); });
    } else {
      init();
    }
  }
})();
