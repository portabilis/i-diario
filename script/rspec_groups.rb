# frozen_string_literal: true

# Divide os specs em grupos de tempo parecido para os jobs paralelos do CI e
# mantém o relatório de tempos por arquivo que a divisão usa.
#
#   ruby script/rspec_groups.rb list <grupo> <total>
#     Imprime os arquivos do grupo (de 1 a <total>), um por linha.
#
#   ruby script/rspec_groups.rb merge <rspec.json>...
#     Grava em spec/rspec_timings.json o tempo de cada arquivo, somado dos
#     relatórios do formatter JSON do RSpec (cada job do CI publica o seu como
#     artefato rspec-timings-<grupo>).
#
# Atualizar o relatório, a partir de um run completo:
#   gh run download <run-id> -p 'rspec-timings-*' -D tmp/rspec-timings
#   ruby script/rspec_groups.rb merge tmp/rspec-timings/*/*.json
#
# A divisão é determinística: o mesmo conjunto de arquivos e o mesmo relatório
# dão os mesmos grupos em todos os jobs, que calculam a lista cada um por si.
# Arquivo com tempo medido vai, do mais lento para o mais rápido, para o grupo
# mais leve até ali. Arquivo sem tempo (spec novo) entra depois, também no grupo
# mais leve, pesando a mediana dos tempos medidos. Arquivo do relatório que não
# existe mais é ignorado.
#
# Ruby puro, sem Bundler nem Rails: roda antes do boot da aplicação.

require 'json'

class RspecGroups
  TIMINGS_PATH = 'spec/rspec_timings.json'
  SPEC_FILES_GLOB = 'spec/**/*_spec.rb'

  def initialize(root)
    @root = root
  end

  def group(index, total)
    groups = Array.new(total) { { weight: 0.0, files: [] } }
    known, unknown = spec_files.partition { |file| timings.key?(file) }

    known.sort_by { |file| [-timings[file], file] }.each do |file|
      add(lightest(groups), file, timings[file])
    end

    unknown_weight = median(known.map { |file| timings[file] }) || 1.0
    unknown.sort.each { |file| add(lightest(groups), file, unknown_weight) }

    groups.fetch(index - 1)[:files].sort
  end

  def merge(json_paths)
    totals = Hash.new(0.0)

    json_paths.each do |path|
      JSON.parse(File.read(path)).fetch('examples').each do |example|
        totals[normalize(example.fetch('file_path'))] += example.fetch('run_time')
      end
    end

    report = totals.sort.map { |file, seconds| [file, seconds.round(3)] }.to_h
    File.write(File.join(@root, TIMINGS_PATH), "#{JSON.pretty_generate(report)}\n")
    report.size
  end

  private

  def spec_files
    Dir.chdir(@root) { Dir.glob(SPEC_FILES_GLOB) }
  end

  def timings
    @timings ||= begin
      path = File.join(@root, TIMINGS_PATH)
      File.exist?(path) ? JSON.parse(File.read(path)) : {}
    end
  end

  # Empate de peso fica com o grupo de menor índice, para a divisão não depender
  # de ordem de hash.
  def lightest(groups)
    groups.each_with_index.min_by { |group, index| [group[:weight], index] }.first
  end

  def add(group, file, weight)
    group[:weight] += weight
    group[:files] << file
  end

  def median(values)
    return if values.empty?

    sorted = values.sort
    middle = sorted.size / 2
    sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
  end

  # O formatter JSON grava o caminho relativo com "./" na frente.
  def normalize(file_path)
    file_path.sub(%r{\A\./}, '')
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.expand_path('..', __dir__)
  command, *args = ARGV

  case command
  when 'list'
    index = Integer(args.fetch(0))
    total = Integer(args.fetch(1))
    abort "grupo #{index} fora de 1..#{total}" unless (1..total).cover?(index)

    # Sem arquivos, o rspec cairia no padrão do .rspec e rodaria a suíte inteira.
    files = RspecGroups.new(root).group(index, total)
    abort "grupo #{index} de #{total} ficou sem arquivos" if files.empty?

    puts files
  when 'merge'
    abort 'informe ao menos um relatório JSON do RSpec' if args.empty?

    count = RspecGroups.new(root).merge(args)
    warn "#{count} arquivos gravados em #{RspecGroups::TIMINGS_PATH}"
  else
    abort 'uso: ruby script/rspec_groups.rb list <grupo> <total> | merge <rspec.json>...'
  end
end
