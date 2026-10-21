/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/learning_objectives_and_skills/bncc_step_fields.js, o
// ponto único da regra que liga cada etapa da BNCC ao campo que só ela usa.

const fs = require('fs');
const path = require('path');

const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/learning_objectives_and_skills/bncc_step_fields.js'
);

beforeAll(() => {
  window.eval(fs.readFileSync(SCRIPT_PATH, 'utf-8'));
});

describe('as etapas do Ensino Fundamental e da EJA', () => {
  it('são as duas etapas que usam componente curricular', () => {
    expect(window.BnccStepFields.ELEMENTARY_STEPS).toEqual([
      'elementary_school',
      'adult_and_youth_education'
    ]);
  });
});

describe('a consulta de Educação Infantil', () => {
  it('reconhece a Educação Infantil', () => {
    expect(window.BnccStepFields.isChildSchool('child_school')).toBe(true);
  });

  it('não reconhece as demais etapas', () => {
    expect(window.BnccStepFields.isChildSchool('elementary_school')).toBe(false);
    expect(window.BnccStepFields.isChildSchool('adult_and_youth_education')).toBe(false);
  });

  it('não reconhece etapa vazia nem valor desconhecido', () => {
    expect(window.BnccStepFields.isChildSchool('')).toBe(false);
    expect(window.BnccStepFields.isChildSchool('empty')).toBe(false);
  });
});

describe('a consulta de Ensino Fundamental e EJA', () => {
  it('reconhece o Ensino Fundamental e a EJA', () => {
    expect(window.BnccStepFields.isElementaryStep('elementary_school')).toBe(true);
    expect(window.BnccStepFields.isElementaryStep('adult_and_youth_education')).toBe(true);
  });

  it('não reconhece a Educação Infantil, etapa vazia nem valor desconhecido', () => {
    expect(window.BnccStepFields.isElementaryStep('child_school')).toBe(false);
    expect(window.BnccStepFields.isElementaryStep('')).toBe(false);
    expect(window.BnccStepFields.isElementaryStep('empty')).toBe(false);
  });
});
