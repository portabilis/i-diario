$(function () {
  'use strict';

  // Regular expression for dd/mm/yyyy date including validation for leap year and more
  var dateRegex = '^(?:(?:31(\\/)(?:0?[13578]|1[02]))\\1|(?:(?:29|30)(\\/)(?:0?[1,3-9]|1[0-2])\\2))(?:(?:1[6-9]|[2-9]\\d)?\\d{2})$|^(?:29(\\/)0?2\\3(?:(?:(?:1[6-9]|[2-9]\\d)?(?:0[48]|[2468][048]|[13579][26])|(?:(?:16|[2468][048]|[3579][26])00))))$|^(?:0?[1-9]|1\\d|2[0-8])(\\/)(?:(?:0?[1-9])|(?:1[0-2]))\\4(?:(?:1[6-9]|[2-9]\\d)?\\d{2})$';

  var flashMessages = new FlashMessages();
  var $classroom = $('#transfer_note_classroom_id');
  var $discipline = $('#transfer_note_discipline_id');
  var $step = $('#transfer_note_step_id');
  var $recordedAt = $('#transfer_note_recorded_at');
  var $student = $('#transfer_note_student_id');

  // Identificador da busca das notas do aluno em andamento: cada troca de campo começa uma busca
  // nova e só a mais recente pode preencher as tabelas. Sem isso, respostas de buscas
  // sobrepostas se somam e cada avaliação aparece duas vezes na tela (e no envio).
  var studentNotesRefreshId = 0;


  $classroom.on('change', async function () {
    var classroom_id = $classroom.select2('val');

    $discipline.val('').select2({ data: [] });

    if (!_.isEmpty(classroom_id)) {
      await getStep();
      await fetchDisciplines(classroom_id);
    } else {
      $discipline.val('').trigger('change');
      $step.select2({ data: [] });
    }
  });

  async function fetchDisciplines(classroom_id) {
    $.ajax({
      url: Routes.disciplines_pt_br_path({ classroom_id: classroom_id, without_grouper: true, format: 'json' }),
      success: handleFetchDisciplinesSuccess,
      error: handleFetchDisciplinesError
    });
  };

  function handleFetchDisciplinesSuccess(disciplines) {
    let selectedDisciplines = disciplines.map(function (discipline) {
      return { id: discipline['id'], text: discipline['description'] };
    });

    $discipline.select2({ data: selectedDisciplines });

    // Define a primeira opção como selecionada por padrão
    $discipline.val(selectedDisciplines[0].id).trigger('change');
  };

  function handleFetchDisciplinesError() {
    flashMessages.error('Ocorreu um erro ao buscar as disciplinas da turma selecionada.');
  };

  async function getStep() {
    let classroom_id = $classroom.select2('val');

    if (!_.isEmpty(classroom_id)) {
      return $.ajax({
        url: Routes.find_step_number_by_classroom_transfer_notes_pt_br_path({
          classroom_id: classroom_id,
          format: 'json'
        }),
        success: handleFetchStepByClassroomSuccess,
        error: handleFetchStepByClassroomError,
      });
    }
  }

  function handleFetchStepByClassroomSuccess(data) {
    let selectedSteps = data.map(function (step) {
      return { id: step['id'], text: step['description'] };
    });

    $step.select2({ data: selectedSteps });

    // Define a primeira opção como selecionada por padrão
    $step.val(selectedSteps[0].id).trigger('change');
  }

  function handleFetchStepByClassroomError() {
    flashMessages.error('Ocorreu um erro ao buscar a etapa da turma.');
  }

  function fetchStudents() {
    var step_id = $step.select2('val');
    var recorded_at = $recordedAt.val();

    $student.select2({ data: [] });

    if (!_.isEmpty(recorded_at.match(dateRegex)) && !_.isEmpty(step_id)) {
      $.ajax({
        url: Routes.students_pt_br_path(),
        data: {
          classroom_id: $classroom.select2('val'),
          date: recorded_at,
          score_type: 'numeric',
          discipline_id: $discipline.select2('val'),
          step_id: step_id
        },
        success: handleFetchStudentsSuccess,
        error: handleFetchStudentsError
      });
    }
  };

  function handleFetchStudentsSuccess(data) {
    var filteredSelectedStudents = data.students.filter(function (student) {
      return !student['exempted_from_discipline'];
    });

    var selectedStudents = _.map(filteredSelectedStudents, function (student) {
      return { id: student['id'], text: student['name'] };
    });

    $student.select2({ data: selectedStudents });

    if (!selectedStudents.find(function (student) { return student.id == $student.select2('val') })) {
      $student.select2('val', '');
    }
  };

  function handleFetchStudentsError() {
    flashMessages.error('Ocorreu um erro ao buscar os alunos da turma selecionada.');
  };

  function fetchStudentOldNotes() {
    var refreshId = studentNotesRefreshId;
    var step_id = $step.select2('val');
    var student_id = $student.select2('val');

    if (!_.isEmpty(step_id) && !_.isEmpty(student_id)) {
      $.ajax({
        url: Routes.old_notes_daily_note_students_pt_br_path(
          {
            classroom_id: $classroom.select2('val'),
            discipline_id: $discipline.select2('val'),
            step_id: step_id,
            student_id: student_id,
            format: 'json'
          }
        ),
        success: function (data) {
          if (refreshId !== studentNotesRefreshId) return;

          handlefetchStudentOldNotesSuccess(data);
        },
        error: function (xhr) {
          if (refreshId !== studentNotesRefreshId) return;

          handlefetchStudentOldNotesError(xhr);
        }
      });
    }
  };

  function handlefetchStudentOldNotesSuccess(data) {
    if (!_.isEmpty(data.old_notes)) {
      $('.no_old_notes_found').hide();

      _.each(data.old_notes, function (old_note) {
        var html = JST['templates/transfer_notes/old_notes_row'](old_note);
        $('#old-notes-rows').append(html);
      });
    }
  };

  function handlefetchStudentOldNotesError(xhr) {
    flashMessages.error((xhr.responseJSON && xhr.responseJSON.error) || 'Ocorreu um erro ao buscar as notas do aluno na turma anterior.');
  };

  function fetchStudentCurrentNotes() {
    var refreshId = studentNotesRefreshId;
    var step_id = $step.select2('val');
    var student_id = $student.select2('val');
    var recorded_at = $recordedAt.val();

    if (!_.isEmpty(step_id) && !_.isEmpty(student_id) && !_.isEmpty(recorded_at.match(dateRegex))) {
      $.ajax({
        url: Routes.current_notes_transfer_notes_pt_br_path(
          {
            classroom_id: $classroom.select2('val'),
            discipline_id: $discipline.select2('val'),
            step_id: step_id,
            student_id: student_id,
            recorded_at: recorded_at,
            format: 'json'
          }
        ),
        success: function (data) {
          if (refreshId !== studentNotesRefreshId) return;

          handlefetchStudentCurrentNotesSuccess(data);
        },
        error: function (xhr) {
          if (refreshId !== studentNotesRefreshId) return;

          handlefetchStudentCurrentNotesError(xhr);
        }
      });
    }
  };

  function handlefetchStudentCurrentNotesSuccess(data) {
    if (!_.isEmpty(data.transfer_notes)) {
      $('.no_current_notes_found').hide();
      var element_counter = 0;

      _.each(data.transfer_notes, function (current_note) {
        current_note.element_id = new Date().getTime() + element_counter++;
        var html = JST['templates/transfer_notes/current_notes_row'](current_note);
        $('#current-notes-rows').append(html);
      });

      $('#current-notes-rows input.decimal').inputmask('customDecimal');
    }
  };

  function handlefetchStudentCurrentNotesError(xhr) {
    flashMessages.error((xhr.responseJSON && xhr.responseJSON.error) || 'Ocorreu um erro ao buscar as notas do aluno na turma atual.');
  };

  function removeStudentOldNotes() {
    $('#old-notes-rows').html('');
    $('.no_old_notes_found').show();
  }

  function removeStudentCurrentNotes() {
    $('#current-notes-rows').html('');
    $('.no_current_notes_found').show();
  }

  $('#transfer_note_copy_notes').on('click', function () {
    $('#old-notes-rows tr').each(function (i) {
      var note = $(this).find('td:eq(1)').text().trim();
      var recovery_note = $(this).find('td:eq(2)').text().trim();
      var $equivalentLine = $('#current-notes-rows tr:eq(' + i + ')');

      if ($equivalentLine.length) {
        if (note.length) {
          $equivalentLine.find('input[id$=_note]').val(note > recovery_note ? note : recovery_note);
        }
      }
    });

    return false;
  });

  function hideExistingTransferNoteAlert() {
    $('#transfer_note_already_exists_alert').hide();
    $('#transfer_note_already_exists_message').text('');
  }

  function loadStudentNotes() {
    fetchStudentOldNotes();
    fetchStudentCurrentNotes();
  }

  // Ao trocar aluno/etapa/data, limpa as seções e o aviso e, se o aluno JÁ possui uma nota
  // de transferência para a mesma turma, disciplina e etapa, apenas exibe o aviso e NÃO
  // carrega as notas (evita que o usuário ache que pode editar por aqui). Caso contrário,
  // carrega normalmente as notas da turma anterior e da turma atual.
  function refreshStudentNotes() {
    var refreshId = ++studentNotesRefreshId;

    removeStudentOldNotes();
    removeStudentCurrentNotes();
    hideExistingTransferNoteAlert();

    var classroom_id = $classroom.select2('val');
    var discipline_id = $discipline.select2('val');
    var step_id = $step.select2('val');
    var student_id = $student.select2('val');

    if (_.isEmpty(classroom_id) || _.isEmpty(discipline_id) || _.isEmpty(step_id) || _.isEmpty(student_id)) {
      loadStudentNotes();
      return;
    }

    $.ajax({
      url: Routes.existing_transfer_note_transfer_notes_pt_br_path({
        classroom_id: classroom_id,
        discipline_id: discipline_id,
        step_id: step_id,
        student_id: student_id,
        format: 'json'
      }),
      // guarda truthiness: num 500 o rescue_from redireciona (302 -> 200 HTML), o jQuery
      // entrega uma String ao success e data.exists fica undefined -> cai no fail-open
      success: function (data) {
        if (refreshId !== studentNotesRefreshId) return;

        if (data && data.exists) {
          var $editLink = $('<a>')
            .attr('href', Routes.edit_transfer_note_pt_br_path(data.id))
            .text('Clique aqui para editar o registro existente.');

          // data.message vem do i18n (fonte única da frase); o link é só o rótulo da ação
          $('#transfer_note_already_exists_message')
            .text(data.message + ' ')
            .append($editLink);
          $('#transfer_note_already_exists_alert').show();
        } else {
          loadStudentNotes();
        }
      },
      error: function () {
        if (refreshId !== studentNotesRefreshId) return;

        // fail-open (a validação do model é a autoridade), mas não silencioso
        flashMessages.error('Ocorreu um erro ao verificar registros existentes do aluno.');
        loadStudentNotes();
      }
    });
  }

  // a chave de duplicidade inclui a disciplina, então trocar a disciplina precisa reverificar
  $discipline.on('change', function () {
    refreshStudentNotes();
  });

  $step.on('change', function () {
    refreshStudentNotes();
    fetchStudents();
  });

  $recordedAt.on('change', function () {
    refreshStudentNotes();
    fetchStudents();
  });

  $student.on('change', function () {
    refreshStudentNotes();
  });

  // Enter pula para o próximo campo de nota em vez de submeter o formulário, igual às
  // telas de avaliação. Assim o professor preenche as notas em sequência sem salvar sem querer.
  $(document).on('keydown', '#current-notes-rows input.decimal', function (e) {
    if (e.keyCode === 13) {
      e.preventDefault();

      var inputs = $('#current-notes-rows input.decimal:not([readonly])');
      var currentIndex = inputs.index(this);

      if (currentIndex < inputs.length - 1) {
        inputs.eq(currentIndex + 1).focus();
      }
    }
  });

  // Rede de segurança: ao submeter (ex.: clique em Salvar), força o blur nos campos de nota
  // para o inputmask finalizar o valor (ex.: "4," -> "4,00") antes do envio.
  $('#current-notes-rows').closest('form').on('submit', function () {
    $(this).find('input.decimal').blur();
  });

  // Não busca as notas atuais via AJAX quando o servidor já renderizou as linhas
  // (ex.: ao reexibir o formulário com erros de validação de nota), evitando duplicar
  // linhas e preservando os valores que o professor havia preenchido.
  if (!$('form[id^=edit_transfer_note]').length && !$('#current-notes-rows tr').length) {
    fetchStudentCurrentNotes();
  }

  fetchStudentOldNotes();
});
