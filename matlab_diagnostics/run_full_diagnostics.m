%% RUN_FULL_DIAGNOSTICS - Single-command entry point for drilling diagnostics
% Delegates the full single-pass workflow (simulation -> physics ->
% diagnostics -> plots -> output persistence) to run_diagnostics_pipeline.

close all;

script_dir = fileparts(mfilename('fullpath'));
if ~isempty(script_dir)
    addpath(script_dir);
end

config = get_default_config();
opts = struct();
opts.write_outputs = true;
opts.generate_plots = true;
opts.output_dir = fullfile(script_dir, '..', 'output');
opts.verbose = true;

results = run_diagnostics_pipeline(config, opts);
