classdef ComplicationsPerturbationsTest < matlab.unittest.TestCase
% COMPLICATIONSPERTURBATIONSTEST Unit and pipeline tests for complication
% triggering, physical sensor responses, and Scenario Perturbation profiles.

    properties (Access = private)
        RepoRoot char
    end

    methods (TestClassSetup)
        function locateRepoAndAddPath(testCase)
            test_dir = fileparts(mfilename('fullpath'));
            testCase.RepoRoot = fileparts(test_dir);
            addpath(fullfile(testCase.RepoRoot, 'matlab_diagnostics'));
        end
    end

    methods (Test)
        function testTriggerComplicationsHandlesBoundsDatetimeAndAllComplicationTypes(testCase)
            config = get_default_config();
            n = 60;
            [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
                createNominalState(n, config);

            % 1) Kick near start of series (also exercises lag index i=8..9 safely)
            drilling_data.data.PorePressure(6:14) = 1.38;

            % 2) Losses in second segment
            drilling_data.data.FractureGradient(18:25) = 1.15;

            % 3) Pack-off with rising SPP/Torque, falling ROP, and packoff_index > 1.0
            packoff_index(28:38) = 1.15;
            cuttings_load(28:38) = 1.15 * config.thresholds.cuttings_capacity_m3;
            drilling_data.data.SPP(28:38) = linspace(200, 290, 11)';
            drilling_data.data.Torque(28:38) = linspace(12, 17, 11)';
            drilling_data.data.ROP(28:38) = linspace(24, 9, 11)';

            % 4) Mechanical sticking: packoff_index > 1.2, Torque > 18, ROP < 5
            packoff_index(40:47) = 1.45;
            cuttings_load(40:47) = 1.45 * config.thresholds.cuttings_capacity_m3;
            drilling_data.data.Torque(40:47) = 22;
            drilling_data.data.ROP(40:47) = 2.0;

            % 5) Differential sticking near end of series (exercises i+duration clamping)
            ecd(52:60) = 1.32;
            drilling_data.data.PorePressure(52:60) = 1.08;
            drilling_data.data.ROP(52:60) = 0;
            drilling_data.data.RPM(52:60) = 0;
            drilling_data.data.Gas(52:60) = 2.0;

            complications = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);

            testCase.verifyTrue(istable(complications));
            testCase.verifyTrue(isdatetime(complications.start_time));
            testCase.verifyTrue(isdatetime(complications.end_time));
            testCase.verifyTrue(iscellstr(complications.type));
            testCase.verifyTrue(iscellstr(complications.mechanism));
            testCase.verifyTrue(all(complications.end_time <= drilling_data.time(end)));
            testCase.verifyTrue(all(complications.end_time >= complications.start_time));

            types = unique(complications.type);
            testCase.verifyTrue(ismember('kick', types), 'Expected kick complication.');
            testCase.verifyTrue(ismember('losses', types), 'Expected losses complication.');
            testCase.verifyTrue(ismember('packoff', types), 'Expected packoff complication.');
            testCase.verifyTrue(ismember('stuck_mechanical', types), ...
                'Expected stuck_mechanical complication.');
            testCase.verifyTrue(ismember('stuck_differential', types), ...
                'Expected stuck_differential complication.');
        end

        function testApplySensorResponseRespectsDrillingPhysicsDirections(testCase)
            config = get_default_config();
            n = 40;
            [base_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
                createNominalState(n, config);

            % --- Kick: PitVolume UP, Gas UP, MudWeight DOWN, SPP DOWN ---
            kick_data = base_data;
            kick_data.data.PorePressure(10:18) = 1.38;
            kick_comp = makeComplicationRow(kick_data.time(10), kick_data.time(16), ...
                kick_data.data.MD(10), 'kick', 'influx', 60);
            kick_out = apply_sensor_response(kick_data, kick_comp, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);

            idx = 11:16;
            testCase.verifyGreaterThan(mean(kick_out.data.PitVolume(idx)), ...
                mean(kick_data.data.PitVolume(idx)));
            testCase.verifyGreaterThan(mean(kick_out.data.Gas(idx)), ...
                mean(kick_data.data.Gas(idx)));
            testCase.verifyLessThan(mean(kick_out.data.MudWeight(idx)), ...
                mean(kick_data.data.MudWeight(idx)));
            testCase.verifyLessThan(mean(kick_out.data.SPP(idx)), ...
                mean(kick_data.data.SPP(idx)), ...
                'Kick must cause standpipe pressure (SPP) to drop, not rise.');

            % --- Losses: PitVolume DOWN, SPP DOWN, pump FlowRate UNCHANGED ---
            loss_data = base_data;
            loss_data.data.FractureGradient(10:18) = 1.15;
            loss_comp = makeComplicationRow(loss_data.time(10), loss_data.time(16), ...
                loss_data.data.MD(10), 'losses', 'fracture', 60);
            loss_out = apply_sensor_response(loss_data, loss_comp, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);

            testCase.verifyLessThan(mean(loss_out.data.PitVolume(idx)), ...
                mean(loss_data.data.PitVolume(idx)));
            testCase.verifyLessThan(mean(loss_out.data.SPP(idx)), ...
                mean(loss_data.data.SPP(idx)));
            testCase.verifyEqual(loss_out.data.FlowRate, loss_data.data.FlowRate, ...
                'AbsTol', 1e-12, ...
                'Losses must leave pump input FlowRate unchanged.');

            % --- Pack-off: SPP UP, Torque UP, ROP DOWN, FlowRate <= baseline ---
            pack_data = base_data;
            pack_idx_vec = packoff_index;
            pack_idx_vec(10:18) = 1.3;
            pack_comp = makeComplicationRow(pack_data.time(10), pack_data.time(16), ...
                pack_data.data.MD(10), 'packoff', 'cuttings_bed', 65);
            pack_out = apply_sensor_response(pack_data, pack_comp, ecd, cuttings_load, ...
                pack_idx_vec, mse, conn_mask, config);

            testCase.verifyGreaterThan(mean(pack_out.data.SPP(idx)), ...
                mean(pack_data.data.SPP(idx)));
            testCase.verifyGreaterThan(mean(pack_out.data.Torque(idx)), ...
                mean(pack_data.data.Torque(idx)));
            testCase.verifyLessThan(mean(pack_out.data.ROP(idx)), ...
                mean(pack_data.data.ROP(idx)));
            testCase.verifyLessThanOrEqual(mean(pack_out.data.FlowRate(idx)), ...
                mean(pack_data.data.FlowRate(idx)));

            % --- Stuck (mechanical): ROP == 0, Hookload UP, Torque UP ---
            mech_data = base_data;
            mech_comp = makeComplicationRow(mech_data.time(10), mech_data.time(18), ...
                mech_data.data.MD(10), 'stuck_mechanical', 'mechanical', 85);
            mech_out = apply_sensor_response(mech_data, mech_comp, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);

            idx_stuck = 11:18;
            testCase.verifyTrue(all(mech_out.data.ROP(idx_stuck) == 0));
            testCase.verifyGreaterThan(mean(mech_out.data.Hookload(idx_stuck)), ...
                mean(mech_data.data.Hookload(idx_stuck)));
            testCase.verifyGreaterThan(mean(mech_out.data.Torque(idx_stuck)), ...
                mean(mech_data.data.Torque(idx_stuck)));

            % --- Stuck (differential): ROP == 0, Hookload UP, Torque UP ---
            diff_data = base_data;
            diff_data.data.PorePressure(10:18) = 1.05;
            diff_data.data.ROP(10:18) = 0;
            diff_data.data.RPM(10:18) = 0;
            diff_comp = makeComplicationRow(diff_data.time(10), diff_data.time(18), ...
                diff_data.data.MD(10), 'stuck_differential', 'differential', 90);
            diff_out = apply_sensor_response(diff_data, diff_comp, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);

            testCase.verifyTrue(all(diff_out.data.ROP(idx_stuck) == 0));
            testCase.verifyGreaterThan(mean(diff_out.data.Hookload(idx_stuck)), ...
                mean(diff_data.data.Hookload(idx_stuck)));
            testCase.verifyGreaterThan(mean(diff_out.data.Torque(idx_stuck)), ...
                mean(diff_data.data.Torque(idx_stuck)));
        end

        function testPerturbedScenarioTriggersAllFourCanonicalComplicationClassesWithoutWarnings(testCase)
            opts = struct('write_outputs', false, 'verbose', false);
            seeds = [42, 7, 99];
            expected_classes = {'kick', 'losses', 'packoff', 'stuck'};

            for k = 1:numel(seeds)
                % Control Scenario (enable_perturbations = false) must trigger zero complications
                ctrl_cfg = get_default_config();
                ctrl_cfg.simulation.random_seed = seeds(k);
                ctrl_cfg.scenario.enable_perturbations = false;

                lastwarn('');
                ctrl_res = run_diagnostics_pipeline(ctrl_cfg, opts);
                [ctrl_warn, ~] = lastwarn;
                testCase.verifyEmpty(ctrl_warn, ...
                    sprintf('Unexpected warning in Control Scenario (seed %d): %s', seeds(k), ctrl_warn));
                testCase.verifyEqual(height(ctrl_res.complications), 0);

                % Perturbed Scenario (enable_perturbations = true) must trigger all 4 canonical classes
                pert_cfg = get_default_config();
                pert_cfg.simulation.random_seed = seeds(k);
                pert_cfg.scenario.enable_perturbations = true;

                lastwarn('');
                pert_res = run_diagnostics_pipeline(pert_cfg, opts);
                [pert_warn, ~] = lastwarn;
                testCase.verifyEmpty(pert_warn, ...
                    sprintf('Unexpected warning in Perturbed Scenario (seed %d): %s', seeds(k), pert_warn));

                % Data schema must remain unchanged (no added channels)
                testCase.verifyEqual( ...
                    pert_res.drilling_data.data.Properties.VariableNames, ...
                    ctrl_res.drilling_data.data.Properties.VariableNames);

                canonical = mapToCanonicalClasses(pert_res.complications.type);
                testCase.verifyEqual(height(pert_res.complications), 4, ...
                    sprintf('Expected 4 continuous complications (1 per perturbation) for seed %d.', seeds(k)));
                for c = 1:numel(expected_classes)
                    cls = expected_classes{c};
                    testCase.verifyTrue(ismember(cls, canonical), ...
                        sprintf('Missing canonical complication class "%s" for seed %d.', cls, seeds(k)));
                end

                % Verify physical response directions on triggered intervals (seed 42 detailed check)
                if seeds(k) == 42
                    verifyPipelineComplicationResponses(testCase, pert_res, ctrl_res);
                end
            end
        end

        function testIndividualScenarioPerturbationProfilesAreConfigurable(testCase)
            opts = struct('write_outputs', false, 'verbose', false);

            cfg = get_default_config();
            cfg.simulation.random_seed = 42;
            cfg.scenario.enable_perturbations = true;
            cfg.scenario.overpressure_zone.enabled = false;

            res = run_diagnostics_pipeline(cfg, opts);
            canonical = mapToCanonicalClasses(res.complications.type);

            testCase.verifyFalse(ismember('kick', canonical), ...
                'Disabling overpressure_zone must suppress kick complication.');
            testCase.verifyTrue(ismember('losses', canonical));
            testCase.verifyTrue(ismember('packoff', canonical));
            testCase.verifyTrue(ismember('stuck', canonical));
        end
    end
end

function canonical = mapToCanonicalClasses(raw_types)
    canonical = cell(size(raw_types));
    for i = 1:numel(raw_types)
        t = raw_types{i};
        if strcmp(t, 'stuck_mechanical') || strcmp(t, 'stuck_differential')
            canonical{i} = 'stuck';
        else
            canonical{i} = t;
        end
    end
    canonical = unique(canonical);
end

function verifyPipelineComplicationResponses(testCase, pert_res, ctrl_res)
    comps = pert_res.complications;
    time = pert_res.drilling_data.time;
    pdata = pert_res.drilling_data.data;
    cdata = ctrl_res.drilling_data.data;
    conn = pert_res.conn_mask;

    % Kick: PitVolume UP, Gas UP, MudWeight DOWN, SPP DOWN vs baseline
    kick_row = comps(find(strcmp(comps.type, 'kick'), 1, 'first'), :);
    k_mask = (time >= kick_row.start_time) & (time <= kick_row.end_time) & ~conn;
    testCase.verifyGreaterThan(mean(pdata.PitVolume(k_mask)), mean(cdata.PitVolume(k_mask)));
    testCase.verifyGreaterThan(mean(pdata.Gas(k_mask)), mean(cdata.Gas(k_mask)));
    testCase.verifyLessThan(mean(pdata.MudWeight(k_mask)), mean(cdata.MudWeight(k_mask)));
    testCase.verifyLessThan(mean(pdata.SPP(k_mask)), mean(cdata.SPP(k_mask)));

    % Losses: PitVolume DOWN, SPP DOWN, pump FlowRate unaffected vs nominal circulating flow
    loss_row = comps(find(strcmp(comps.type, 'losses'), 1, 'first'), :);
    l_mask = (time >= loss_row.start_time) & (time <= loss_row.end_time) & ~conn;
    testCase.verifyLessThan(mean(pdata.PitVolume(l_mask)), mean(cdata.PitVolume(l_mask)));
    testCase.verifyLessThan(mean(pdata.SPP(l_mask)), mean(cdata.SPP(l_mask)));
    testCase.verifyEqual(mean(pdata.FlowRate(l_mask)), mean(cdata.FlowRate(l_mask)), 'AbsTol', 50);

    % Pack-off: packoff_index > 1.0, Torque UP, ROP DOWN
    pack_row = comps(find(strcmp(comps.type, 'packoff'), 1, 'first'), :);
    p_mask = (time >= pack_row.start_time) & (time <= pack_row.end_time) & ~conn;
    testCase.verifyGreaterThan(max(pert_res.packoff_index(p_mask)), 1.0);
    testCase.verifyGreaterThan(mean(pdata.Torque(p_mask)), mean(cdata.Torque(p_mask)));
    testCase.verifyLessThan(mean(pdata.ROP(p_mask)), mean(cdata.ROP(p_mask)));

    % Stuck: ROP == 0 on non-connection stuck interval, Hookload UP vs drilling baseline
    stuck_idx = find(strcmp(comps.type, 'stuck_mechanical') | strcmp(comps.type, 'stuck_differential'), 1, 'first');
    stuck_row = comps(stuck_idx, :);
    s_mask = (time >= stuck_row.start_time) & (time <= stuck_row.end_time) & ~conn;
    testCase.verifyGreaterThan(sum(s_mask), 0);
    testCase.verifyTrue(all(pdata.ROP(s_mask) == 0));
    testCase.verifyGreaterThan(mean(pdata.Hookload(s_mask)), mean(cdata.Hookload(s_mask)));
end

function [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
    createNominalState(n, config)
    start_time = datetime('2026-06-01 00:00:00');
    time = start_time + minutes((0:n-1)' * config.simulation.dt_minutes);

    MD = linspace(2500, 2800, n)';
    TVD = MD * 0.95;
    ROP = repmat(22.0, n, 1);
    WOB = repmat(15.0, n, 1);
    RPM = repmat(120.0, n, 1);
    Torque = repmat(12.0, n, 1);
    Hookload = repmat(55.0, n, 1);
    SPP = repmat(210.0, n, 1);
    FlowRate = repmat(1800.0, n, 1);
    MudWeight = repmat(1.18, n, 1);
    ECD = repmat(1.26, n, 1);
    PitVolume = repmat(50.0, n, 1);
    Gas = repmat(0.8, n, 1);
    PorePressure = repmat(1.10, n, 1);
    FractureGradient = repmat(1.70, n, 1);

    drilling_data = struct();
    drilling_data.time = time;
    drilling_data.data = table(MD, TVD, ROP, WOB, RPM, Torque, Hookload, ...
        SPP, FlowRate, MudWeight, ECD, PitVolume, Gas, PorePressure, FractureGradient);

    ecd = ECD;
    cuttings_load = zeros(n, 1);
    packoff_index = zeros(n, 1);
    mse = repmat(700.0, n, 1);
    conn_mask = false(n, 1);
end

function row = makeComplicationRow(start_time, end_time, start_md, comp_type, mechanism, severity)
    row = table(start_time, end_time, start_md, {comp_type}, {mechanism}, severity, ...
        'VariableNames', {'start_time', 'end_time', 'start_md', 'type', 'mechanism', 'severity'});
end
