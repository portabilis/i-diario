$(function() {
  'use strict';

  var $stepFilter = $('#filter_by_step');
  var $disciplineFilter = $('#filter_by_discipline');
  var $fieldOfExperienceFilter = $('#filter_by_field_of_experience');
  var $disciplineContainer = $('.discipline-filter');
  var $fieldOfExperienceContainer = $('.field-of-experience-filter');

  if ($stepFilter.length === 0) {
    return;
  }

  // Componente curricular e campo de experiência são exclusivos da etapa: ao trocar de etapa o
  // valor do filtro incompatível é descartado, senão a busca sairia combinando os dois.
  function clearIncompatibleFilter(step) {
    if (BnccStepFields.isChildSchool(step)) {
      $disciplineFilter.select2('val', '');
    } else if (BnccStepFields.isElementaryStep(step)) {
      $fieldOfExperienceFilter.select2('val', '');
    }
  }

  function toggleFiltersByStep(step) {
    $disciplineContainer.toggle(!BnccStepFields.isChildSchool(step));
    $fieldOfExperienceContainer.toggle(!BnccStepFields.isElementaryStep(step));
  }

  // Limpa o filtro incompatível antes de o index.js global serializar o formulário no change
  $stepFilter.on('select2-selecting', function(e) {
    clearIncompatibleFilter(e.val);
  });

  $stepFilter.on('change', function() {
    toggleFiltersByStep($stepFilter.val());
  });

  toggleFiltersByStep($stepFilter.val());
});
