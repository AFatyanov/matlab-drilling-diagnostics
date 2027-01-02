function formations = generate_formation_model(verbose)
% GENERATE_FORMATION_MODEL Create a synthetic geological formation table.
%
% Input (optional):
%   verbose    - logical flag or config struct controlling console logging
%                (defaults to true).
%
% Output:
%   formations - table defining depth intervals, lithology, rock mechanical
%                properties, gas/permeability/instability indices, and pore
%                pressure / fracture gradients [g/cm^3].

    % Formation depth intervals [m MD]
    top_md = [2000; 2350; 2600; 3000; 3400];
    bottom_md = [2350; 2600; 3000; 3400; 5000];

    lithology = {'shale'; 'sandstone'; 'carbonate'; 'shale'; 'sandstone'};

    % Unconfined compressive strength [MPa]
    ucs = [35; 55; 90; 45; 60];

    % Formation abrasiveness index [0-1]
    abrasiveness = [0.3; 0.7; 0.8; 0.4; 0.6];

    % Relative drillability factor (1.0 = nominal)
    drillability = [1.2; 0.9; 0.55; 1.0; 0.85];

    % Formation gas potential index [0-1]
    gas_potential = [0.2; 0.8; 0.3; 0.5; 0.9];

    % Formation permeability index [0-1]
    permeability_index = [0.1; 0.8; 0.2; 0.3; 0.7];

    % Wellbore instability index [0-1]
    instability_index = [0.4; 0.2; 0.1; 0.6; 0.3];

    % Nominal pressure gradients [g/cm^3 equivalent]
    pp_gradient = [1.05; 1.10; 1.08; 1.12; 1.15];
    fg_gradient = [1.65; 1.70; 1.75; 1.68; 1.72];

    % Assemble formations table
    formations = table();
    formations.TopMD = top_md;
    formations.BottomMD = bottom_md;
    formations.Lithology = lithology;
    formations.UCS_MPa = ucs;
    formations.Abrasiveness = abrasiveness;
    formations.Drillability = drillability;
    formations.GasPotential = gas_potential;
    formations.PermeabilityIndex = permeability_index;
    formations.InstabilityIndex = instability_index;
    formations.PPGradient = pp_gradient;
    formations.FGGradient = fg_gradient;

    if nargin < 1 || is_verbose_logging(verbose)
        fprintf('    Formation model initialized: %d formations\n', height(formations));
    end
end
