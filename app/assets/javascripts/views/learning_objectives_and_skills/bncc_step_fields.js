// Campo exclusivo de cada etapa da BNCC: a Educação Infantil usa campo de experiência, o Ensino
// Fundamental e a EJA usam componente curricular. Valores de BnccSteps.
window.BnccStepFields = (function() {
  'use strict';

  var CHILD_SCHOOL_STEP = 'child_school';
  var ELEMENTARY_STEPS = ['elementary_school', 'adult_and_youth_education'];

  return {
    ELEMENTARY_STEPS: ELEMENTARY_STEPS,
    isChildSchool: function(step) {
      return step === CHILD_SCHOOL_STEP;
    },
    isElementaryStep: function(step) {
      return ELEMENTARY_STEPS.indexOf(step) !== -1;
    }
  };
})();
