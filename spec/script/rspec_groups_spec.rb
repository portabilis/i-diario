# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'tmpdir'
require_relative '../../script/rspec_groups'

RSpec.describe RspecGroups do
  around do |example|
    Dir.mktmpdir do |root|
      @root = root
      example.run
    end
  end

  def create_spec_files(*paths)
    paths.each do |path|
      full_path = File.join(@root, path)
      FileUtils.mkdir_p(File.dirname(full_path))
      File.write(full_path, '')
    end
  end

  def write_timings(timings)
    File.write(File.join(@root, described_class::TIMINGS_PATH), JSON.generate(timings))
  end

  def groups(total)
    (1..total).map { |index| described_class.new(@root).group(index, total) }
  end

  describe '#group' do
    it 'puts every spec file in exactly one group' do
      files = (1..10).map { |index| "spec/models/model_#{index}_spec.rb" }
      create_spec_files(*files)
      write_timings('spec/models/model_1_spec.rb' => 30.0, 'spec/models/model_2_spec.rb' => 5.0)

      expect(groups(4).flatten).to match_array(files)
    end

    it 'balances the groups by the measured time of each file' do
      create_spec_files('spec/a_spec.rb', 'spec/b_spec.rb', 'spec/c_spec.rb', 'spec/d_spec.rb')
      write_timings(
        'spec/a_spec.rb' => 10.0, 'spec/b_spec.rb' => 6.0, 'spec/c_spec.rb' => 5.0, 'spec/d_spec.rb' => 1.0
      )

      expect(groups(2)).to eq([%w[spec/a_spec.rb spec/d_spec.rb], %w[spec/b_spec.rb spec/c_spec.rb]])
    end

    it 'puts a file without measured time in the lightest group' do
      create_spec_files('spec/slow_spec.rb', 'spec/fast_spec.rb', 'spec/new_spec.rb')
      write_timings('spec/slow_spec.rb' => 100.0, 'spec/fast_spec.rb' => 1.0)

      expect(groups(2)).to eq([%w[spec/slow_spec.rb], %w[spec/fast_spec.rb spec/new_spec.rb]])
    end

    it 'ignores timed files that no longer exist' do
      create_spec_files('spec/a_spec.rb')
      write_timings('spec/a_spec.rb' => 1.0, 'spec/removed_spec.rb' => 50.0)

      expect(groups(2)).to eq([%w[spec/a_spec.rb], []])
    end

    it 'splits by file count when there is no timings report' do
      create_spec_files('spec/a_spec.rb', 'spec/b_spec.rb', 'spec/c_spec.rb', 'spec/d_spec.rb')

      expect(groups(2).map(&:size)).to eq([2, 2])
    end
  end

  describe '#merge' do
    it 'sums the run time of the examples of each file' do
      report_path = File.join(@root, 'rspec.json')
      FileUtils.mkdir_p(File.join(@root, 'spec'))
      File.write(report_path, JSON.generate(
        'examples' => [
          { 'file_path' => './spec/a_spec.rb', 'run_time' => 1.5 },
          { 'file_path' => './spec/a_spec.rb', 'run_time' => 2.0 },
          { 'file_path' => './spec/b_spec.rb', 'run_time' => 0.25 }
        ]
      ))

      described_class.new(@root).merge([report_path])

      timings = JSON.parse(File.read(File.join(@root, described_class::TIMINGS_PATH)))
      expect(timings).to eq('spec/a_spec.rb' => 3.5, 'spec/b_spec.rb' => 0.25)
    end
  end
end
