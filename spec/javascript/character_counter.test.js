/**
 * @jest-environment jsdom
 */

const {
  countCharacters,
  counterState,
  overLimitMessage,
  init
} = require('../../app/assets/javascripts/character_counter');

const LIMIT = 10;

function renderField({ value = '', allowSavedValue, tag = 'input' } = {}) {
  document.body.innerHTML = `
    <div class="control-group">
      <label for="description"><abbr title="required">*</abbr> Descrição</label>
      <div class="controls">
        <${tag} id="description" data-character-limit="${LIMIT}"
          ${allowSavedValue === undefined ? '' : `data-character-limit-allow-saved-value="${allowSavedValue}"`}
        ></${tag}>
        <p class="help-block">Texto de ajuda</p>
      </div>
    </div>
  `;

  const field = document.getElementById('description');
  field.value = value;
  init();

  return field;
}

function typeInto(field, value) {
  field.value = value;
  field.dispatchEvent(new Event('input', { bubbles: true }));
}

const counter = () => document.querySelector('.character-counter');
const message = () => document.querySelector('.character-counter-message');
const status = () => document.getElementById('description-character-counter-status');

describe('countCharacters', () => {
  it('counts a surrogate pair as a single character', () => {
    expect(countCharacters('a😀b')).toBe(3);
  });

  it('counts a line break as the two characters the server receives', () => {
    expect(countCharacters('a\nb')).toBe(4);
    expect(countCharacters('a\r\nb')).toBe(4);
  });
});

describe('counterState', () => {
  it('is over the limit when the value exceeds it', () => {
    expect(counterState({ value: 'a'.repeat(12), limit: LIMIT })).toEqual({
      length: 12,
      excess: 2,
      overLimit: true
    });
  });

  it('accepts the saved value over the limit while it is unchanged', () => {
    const saved = 'a'.repeat(12);

    expect(
      counterState({ value: saved, limit: LIMIT, allowSavedValue: true, savedValue: saved }).overLimit
    ).toBe(false);
    expect(
      counterState({ value: saved + 'b', limit: LIMIT, allowSavedValue: true, savedValue: saved }).overLimit
    ).toBe(true);
  });
});

describe('overLimitMessage', () => {
  it('uses the singular for a single character', () => {
    expect(overLimitMessage('Descrição', 80, 1)).toBe(
      'Descrição deve ter no máximo 80 caracteres. Você excedeu 1 caractere.'
    );
  });
});

describe('init', () => {
  beforeEach(() => {
    jest.useFakeTimers();
  });

  afterEach(() => {
    jest.useRealTimers();
  });

  it('renders the counter right after the field, before the hint', () => {
    renderField({ value: 'abc' });

    expect(document.getElementById('description').nextElementSibling).toBe(counter());
    expect(counter().textContent).toBe(`3/${LIMIT}`);
    expect(message().hidden).toBe(true);
  });

  it('keeps the whole pasted text and flags the excess with the field label', () => {
    const field = renderField();

    typeInto(field, 'a'.repeat(LIMIT + 2));

    expect(field.value).toHaveLength(LIMIT + 2);
    expect(counter().textContent).toBe(`12/${LIMIT}`);
    expect(counter().classList).toContain('character-counter-over');
    expect(message().hidden).toBe(false);
    expect(message().textContent).toBe(
      'Descrição deve ter no máximo 10 caracteres. Você excedeu 2 caracteres.'
    );
    expect(field.getAttribute('aria-invalid')).toBe('true');
    expect(field.classList).toContain('character-counter-field-over');
  });

  it('clears the error state once the text fits the limit again', () => {
    const field = renderField();

    typeInto(field, 'a'.repeat(LIMIT + 1));
    typeInto(field, 'a'.repeat(LIMIT));

    expect(counter().classList).not.toContain('character-counter-over');
    expect(message().hidden).toBe(true);
    expect(field.hasAttribute('aria-invalid')).toBe(false);
  });

  it('flags a server re-rendered value over the limit on load', () => {
    const field = renderField({ value: 'a'.repeat(LIMIT + 1), allowSavedValue: 'false' });

    expect(counter().classList).toContain('character-counter-over');
    expect(field.getAttribute('aria-invalid')).toBe('true');
  });

  describe('when the saved value is allowed', () => {
    it('stays neutral over the limit until the value is edited', () => {
      const field = renderField({ value: 'a'.repeat(LIMIT + 5), allowSavedValue: 'true' });

      expect(counter().textContent).toBe(`15/${LIMIT}`);
      expect(counter().classList).not.toContain('character-counter-over');
      expect(message().hidden).toBe(true);

      typeInto(field, 'a'.repeat(LIMIT + 4));

      expect(counter().classList).toContain('character-counter-over');
      expect(message().textContent).toContain('Você excedeu 4 caracteres.');
    });
  });

  it('announces the state to screen readers only after a pause in typing', () => {
    const field = renderField();

    expect(field.getAttribute('aria-describedby')).toBe('description-character-counter-status');
    expect(status().getAttribute('aria-live')).toBe('polite');
    expect(status().textContent).toBe('Você pode digitar mais 10 caracteres.');

    typeInto(field, 'a'.repeat(LIMIT + 1));

    expect(status().textContent).toBe('Você pode digitar mais 10 caracteres.');

    jest.advanceTimersByTime(1000);

    expect(status().textContent).toBe(
      'Descrição deve ter no máximo 10 caracteres. Você excedeu 1 caractere.'
    );
  });

  it('works on a textarea', () => {
    const field = renderField({ tag: 'textarea' });

    typeInto(field, 'linha 1\nlinha 2');

    expect(counter().textContent).toBe(`16/${LIMIT}`);
    expect(counter().classList).toContain('character-counter-over');
  });

  it('does not build a second counter when initialized again', () => {
    renderField();

    init();

    expect(document.querySelectorAll('.character-counter')).toHaveLength(1);
  });
});
