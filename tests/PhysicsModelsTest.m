classdef PhysicsModelsTest < matlab.unittest.TestCase
% PHYSICSMODELSTEST Analytical and physical invariant tests for pure physics modules.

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
        function testCalculateMseMatchesTealeAnalyticalValuesAndReturnsNanOnConnections(testCase)
            config = get_default_config();
            config.geometry.bit_diameter_m = 0.2159; % 8.5 in

            drilling_data = struct();
            drilling_data.data = table( ...
                [15; 20; 0; 10], ...
                [120; 90; 0; 60], ...
                [12; 15; 2; 8], ...
                [25; 10; 0; 0.05], ...
                'VariableNames', {'WOB', 'RPM', 'Torque', 'ROP'});

            [mse, mse_axial, mse_rotational] = calculate_mse(drilling_data, config);

            % Independently computed Teale (1965) reference values in MPa
            % Row 1: WOB=15 t, RPM=120, Torque=12 kN*m, ROP=25 m/h, d=0.2159 m
            testCase.verifyEqual(mse_axial(1), 4.0180632, 'RelTol', 1e-5);
            testCase.verifyEqual(mse_rotational(1), 593.141697, 'RelTol', 1e-5);
            testCase.verifyEqual(mse(1), 597.159760, 'RelTol', 1e-5);

            % Row 2: WOB=20 t, RPM=90, Torque=15 kN*m, ROP=10 m/h, d=0.2159 m
            testCase.verifyEqual(mse_axial(2), 5.3574176, 'RelTol', 1e-5);
            testCase.verifyEqual(mse_rotational(2), 1390.175852, 'RelTol', 1e-5);
            testCase.verifyEqual(mse(2), 1395.533270, 'RelTol', 1e-5);

            % Sum invariant on drilling points
            testCase.verifyEqual(mse(1:2), mse_axial(1:2) + mse_rotational(1:2), 'AbsTol', 1e-10);

            % Connection (row 3) and non-drilling low-ROP interval (row 4) must be NaN
            testCase.verifyTrue(all(isnan(mse(3:4))));
            testCase.verifyTrue(all(isnan(mse_axial(3:4))));
            testCase.verifyTrue(all(isnan(mse_rotational(3:4))));
        end

        function testCalculateHydraulicsSeparatesMdFrictionFromTvdHydrostaticEcd(testCase)
            config = get_default_config();

            drilling_data = struct();
            drilling_data.data = table( ...
                [2000; 3000; 3000; 3000], ...
                [2000; 2000; 2500; 2500], ...
                [1800; 1800; 1800; 0], ...
                [1.18; 1.18; 1.18; 1.18], ...
                'VariableNames', {'MD', 'TVD', 'FlowRate', 'MudWeight'});
            cuttings_load = [0.5; 0.5; 0.5; 0.5];

            [ecd, annular_velocity, dp_annulus, dp_cuttings] = ...
                calculate_hydraulics(drilling_data, cuttings_load, config);

            % Increasing MD by 1.5x at constant TVD scales both friction and cuttings losses by 1.5x
            testCase.verifyGreaterThan(dp_annulus(1), 0);
            testCase.verifyGreaterThan(dp_cuttings(1), 0);
            testCase.verifyEqual(dp_annulus(2) / dp_annulus(1), 1.5, 'RelTol', 1e-9);
            testCase.verifyEqual(dp_cuttings(2) / dp_cuttings(1), 1.5, 'RelTol', 1e-9);
            testCase.verifyEqual((ecd(2) - 1.18) / (ecd(1) - 1.18), 1.5, 'RelTol', 1e-9);

            % Increasing TVD at constant MD leaves pressure losses unchanged and reduces ECD increment
            testCase.verifyEqual(dp_annulus(3), dp_annulus(2), 'RelTol', 1e-12);
            testCase.verifyEqual(dp_cuttings(3), dp_cuttings(2), 'RelTol', 1e-12);
            testCase.verifyEqual((ecd(3) - 1.18) / (ecd(2) - 1.18), 2000 / 2500, 'RelTol', 1e-9);

            % Hydrostatic ECD conversion uses TVD and configured rho_scale
            for i = 1:3
                reconstructed_dp = (ecd(i) - drilling_data.data.MudWeight(i)) * ...
                    config.physics.rho_scale * drilling_data.data.TVD(i);
                testCase.verifyEqual(reconstructed_dp, dp_annulus(i) + dp_cuttings(i), 'RelTol', 1e-9);
            end

            % Static condition (no circulation) returns zero annular loss and static MudWeight
            testCase.verifyEqual(annular_velocity(4), 0, 'AbsTol', 1e-12);
            testCase.verifyEqual(dp_annulus(4), 0, 'AbsTol', 1e-12);
            testCase.verifyEqual(ecd(4), 1.18, 'AbsTol', 1e-12);
        end

        function testCalculateHydraulicsUsesConfiguredPhysicsRheologyAndGeometry(testCase)
            base_cfg = get_default_config();

            drilling_data = struct();
            drilling_data.data = table( ...
                2500, 2375, 1800, 1.18, ...
                'VariableNames', {'MD', 'TVD', 'FlowRate', 'MudWeight'});
            cuttings_load = 0.5;

            [ecd_base, av_base, dp_ann_base, dp_cut_base] = ...
                calculate_hydraulics(drilling_data, cuttings_load, base_cfg);

            % Nominal ECD with zero cuttings must sit realistically between PP and FG (~1.22-1.30 g/cm3)
            [ecd_clean, ~, ~, ~] = calculate_hydraulics(drilling_data, 0, base_cfg);
            testCase.verifyGreaterThanOrEqual(ecd_clean, 1.22);
            testCase.verifyLessThanOrEqual(ecd_clean, 1.30);

            % Doubling k_hyd doubles annular friction loss only
            cfg_khyd = base_cfg;
            cfg_khyd.physics.k_hyd = base_cfg.physics.k_hyd * 2;
            [~, ~, dp_ann_khyd, dp_cut_khyd] = ...
                calculate_hydraulics(drilling_data, cuttings_load, cfg_khyd);
            testCase.verifyEqual(dp_ann_khyd, dp_ann_base * 2, 'RelTol', 1e-9);
            testCase.verifyEqual(dp_cut_khyd, dp_cut_base, 'RelTol', 1e-12);

            % Doubling rheology_factor doubles annular friction loss
            cfg_rheo = base_cfg;
            cfg_rheo.fluid.rheology_factor = base_cfg.fluid.rheology_factor * 2;
            [~, ~, dp_ann_rheo, ~] = ...
                calculate_hydraulics(drilling_data, cuttings_load, cfg_rheo);
            testCase.verifyEqual(dp_ann_rheo, dp_ann_base * 2, 'RelTol', 1e-9);

            % Narrower annulus (larger pipe OD) increases annular velocity and annular friction loss
            cfg_narrow = base_cfg;
            cfg_narrow.geometry.pipe_od_m = base_cfg.geometry.pipe_od_m + 0.02;
            [ecd_narrow, av_narrow, dp_ann_narrow, ~] = ...
                calculate_hydraulics(drilling_data, cuttings_load, cfg_narrow);
            testCase.verifyGreaterThan(av_narrow, av_base);
            testCase.verifyGreaterThan(dp_ann_narrow, dp_ann_base);
            testCase.verifyGreaterThan(ecd_narrow, ecd_base);

            % Doubling k_cuttings doubles cuttings pressure loss only
            cfg_kcut = base_cfg;
            cfg_kcut.physics.k_cuttings = base_cfg.physics.k_cuttings * 2;
            [~, ~, dp_ann_kcut, dp_cut_kcut] = ...
                calculate_hydraulics(drilling_data, cuttings_load, cfg_kcut);
            testCase.verifyEqual(dp_cut_kcut, dp_cut_base * 2, 'RelTol', 1e-9);
            testCase.verifyEqual(dp_ann_kcut, dp_ann_base, 'RelTol', 1e-12);
        end

        function testCalculateHoleCleaningRemainsBoundedUnderNominalDrilling(testCase)
            config = get_default_config();
            n = 200;

            drilling_data = struct();
            drilling_data.data = table( ...
                repmat(2500, n, 1), ...
                repmat(2375, n, 1), ...
                repmat(config.refs.ROP, n, 1), ...
                repmat(config.refs.RPM, n, 1), ...
                repmat(config.refs.FlowRate, n, 1), ...
                repmat(config.fluid.mud_weight_base, n, 1), ...
                'VariableNames', {'MD', 'TVD', 'ROP', 'RPM', 'FlowRate', 'MudWeight'});

            [~, annular_velocity, ~, ~] = calculate_hydraulics( ...
                drilling_data, zeros(n, 1), config);

            [cuttings_load, cleaning_efficiency, packoff_index] = ...
                calculate_hole_cleaning(drilling_data, annular_velocity, config);

            % Nominal drilling must remain bounded without upward drift and packoff_index < 1.0
            testCase.verifyGreaterThan(min(cleaning_efficiency), 0);
            testCase.verifyLessThanOrEqual(max(cleaning_efficiency), 1.0);
            testCase.verifyLessThan(max(packoff_index), 1.0);
            testCase.verifyLessThanOrEqual(cuttings_load(end), cuttings_load(1) + 0.1);
        end

        function testCalculateHoleCleaningSeparatesCapacityThresholdFromPackoffIndexThreshold(testCase)
            config = get_default_config();

            % Separate Cuttings Capacity Threshold (m^3) from dimensionless Pack-off Index threshold (1.0)
            testCase.verifyTrue(isfield(config.thresholds, 'cuttings_capacity_m3'));
            testCase.verifyGreaterThan(config.thresholds.cuttings_capacity_m3, 0);
            testCase.verifyEqual(config.thresholds.packoff_index, 1.0, 'AbsTol', 1e-12);

            % Degraded flow & RPM while drilling should accumulate cuttings (m^3) and exceed packoff_index = 1.0
            n_degraded = 20;
            n_cleanup = 10;
            n = n_degraded + n_cleanup;
            rop = [repmat(25, n_degraded, 1); zeros(n_cleanup, 1)];
            rpm = [repmat(50, n_degraded, 1); repmat(120, n_cleanup, 1)];
            flow = [repmat(750, n_degraded, 1); repmat(1800, n_cleanup, 1)];

            drilling_data = struct();
            drilling_data.data = table( ...
                repmat(2500, n, 1), ...
                repmat(2375, n, 1), ...
                rop, rpm, flow, ...
                repmat(1.18, n, 1), ...
                'VariableNames', {'MD', 'TVD', 'ROP', 'RPM', 'FlowRate', 'MudWeight'});

            [~, annular_velocity, ~, ~] = calculate_hydraulics( ...
                drilling_data, zeros(n, 1), config);

            [cuttings_load, ~, packoff_index] = ...
                calculate_hole_cleaning(drilling_data, annular_velocity, config);

            % Cuttings accumulate during degraded cleaning and exceed critical Pack-off Index (1.0)
            testCase.verifyGreaterThan(cuttings_load(n_degraded), config.thresholds.cuttings_capacity_m3);
            testCase.verifyGreaterThan(packoff_index(n_degraded), 1.0);
            testCase.verifyEqual(packoff_index, cuttings_load / config.thresholds.cuttings_capacity_m3, 'RelTol', 1e-12);

            % Restoring circulation with ROP=0 clears the accumulated cuttings bed
            testCase.verifyLessThan(cuttings_load(end), cuttings_load(n_degraded));

            % Changing packoff_index trigger threshold must NOT change computed packoff_index
            cfg_alt_trigger = config;
            cfg_alt_trigger.thresholds.packoff_index = 2.5;
            [~, ~, packoff_alt_trigger] = calculate_hole_cleaning( ...
                drilling_data, annular_velocity, cfg_alt_trigger);
            testCase.verifyEqual(packoff_alt_trigger, packoff_index, 'AbsTol', 1e-12);

            % Doubling cuttings_capacity_m3 halves computed packoff_index
            cfg_double_cap = config;
            cfg_double_cap.thresholds.cuttings_capacity_m3 = config.thresholds.cuttings_capacity_m3 * 2;
            [~, ~, packoff_double_cap] = calculate_hole_cleaning( ...
                drilling_data, annular_velocity, cfg_double_cap);
            testCase.verifyEqual(packoff_double_cap, packoff_index / 2, 'RelTol', 1e-12);
        end
    end
end
