function events = build_detection_table(event_list, time, md, level_num)
% BUILD_DETECTION_TABLE Build standardized Detection table for Level 1-3 detectors.
%
% Inputs:
%   event_list - cell array of structs with fields:
%                start_idx, end_idx, type, confidence, description
%   time       - datetime vector [Nx1]
%   md         - Measured Depth vector [Nx1], m
%   level_num  - scalar numeric detector level (1, 2, or 3)
%
% Output:
%   events     - table of Detection intervals with columns:
%                start_time, end_time, start_md, event_type, level,
%                confidence, description

    if isempty(event_list)
        events = table( ...
            datetime.empty(0, 1), ...
            datetime.empty(0, 1), ...
            double.empty(0, 1), ...
            cell.empty(0, 1), ...
            double.empty(0, 1), ...
            double.empty(0, 1), ...
            cell.empty(0, 1), ...
            'VariableNames', {'start_time', 'end_time', 'start_md', ...
                              'event_type', 'level', 'confidence', 'description'});
        return;
    end

    n_events = numel(event_list);
    start_time_arr = NaT(n_events, 1);
    end_time_arr = NaT(n_events, 1);
    start_md_arr = zeros(n_events, 1);
    event_type_arr = cell(n_events, 1);
    level_arr = repmat(level_num, n_events, 1);
    confidence_arr = zeros(n_events, 1);
    description_arr = cell(n_events, 1);

    for i = 1:n_events
        evt = event_list{i};
        start_time_arr(i) = time(evt.start_idx);
        end_time_arr(i) = time(evt.end_idx);
        start_md_arr(i) = md(evt.start_idx);
        event_type_arr{i} = evt.type;
        confidence_arr(i) = evt.confidence;
        description_arr{i} = evt.description;
    end

    events = table(start_time_arr, end_time_arr, start_md_arr, event_type_arr, ...
        level_arr, confidence_arr, description_arr, ...
        'VariableNames', {'start_time', 'end_time', 'start_md', ...
                          'event_type', 'level', 'confidence', 'description'});
end
