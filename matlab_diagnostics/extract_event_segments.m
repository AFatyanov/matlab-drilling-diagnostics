function segments = extract_event_segments(condition_mask, min_points, max_gap, blocked_mask)
% EXTRACT_EVENT_SEGMENTS Extract all contiguous true intervals from a boolean mask.
%
% Implements offline/batch boolean-mask segmentation (ADR-0003), extracting
% every contiguous run of true samples whose length is at least min_points.
% Optionally bridges short false gaps up to max_gap samples as long as the
% bridged gap does not intersect blocked_mask (e.g., planned Connections).
%
% Syntax:
%   segments = extract_event_segments(condition_mask, min_points)
%   segments = extract_event_segments(condition_mask, min_points, max_gap)
%   segments = extract_event_segments(condition_mask, min_points, max_gap, blocked_mask)
%
% Inputs:
%   condition_mask - logical vector [Nx1]
%   min_points     - minimum inclusive segment length in samples (default: 1)
%   max_gap        - maximum false gap length in samples to bridge (default: 0)
%   blocked_mask   - optional logical vector [Nx1] marking indices that must
%                    never be bridged across (e.g., conn_mask)
%
% Output:
%   segments       - [Kx2] integer matrix of [start_idx, end_idx] rows

    mask = logical(condition_mask(:));
    n = numel(mask);

    if nargin < 2 || isempty(min_points)
        min_points = 1;
    end
    if nargin < 3 || isempty(max_gap)
        max_gap = 0;
    end
    has_blocked = (nargin >= 4 && ~isempty(blocked_mask));
    if has_blocked
        blocked = logical(blocked_mask(:));
    else
        blocked = false(n, 1);
    end

    if n == 0 || ~any(mask)
        segments = zeros(0, 2);
        return;
    end

    transitions = diff([false; mask; false]);
    starts = find(transitions == 1);
    ends = find(transitions == -1) - 1;

    % Merge adjacent runs separated by short non-blocked gaps
    if max_gap > 0 && numel(starts) > 1
        merged_starts = starts(1);
        merged_ends = ends(1);

        for k = 2:numel(starts)
            gap_start = merged_ends(end) + 1;
            gap_end = starts(k) - 1;
            gap_len = gap_end - gap_start + 1;

            can_bridge = (gap_len <= max_gap) && (~any(blocked(gap_start:gap_end)));
            if can_bridge
                merged_ends(end) = ends(k);
            else
                merged_starts(end+1, 1) = starts(k); %#ok<AGROW>
                merged_ends(end+1, 1) = ends(k); %#ok<AGROW>
            end
        end

        starts = merged_starts;
        ends = merged_ends;
    end

    lengths = ends - starts + 1;
    keep = lengths >= min_points;

    segments = [starts(keep), ends(keep)];
end
