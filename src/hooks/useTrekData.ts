/**
 * Custom hook for managing trek state and data
 */

import { useState, useCallback, useMemo, useTransition, useEffect, useRef } from 'react';
import { useJourneys } from '../contexts/JourneysContext';
import { calculateStats, generateElevationProfile } from '../utils/stats';
import type { TrekConfig, TrekData, Camp, ExtendedStats, ElevationProfile, ViewMode } from '../types/trek';

/**
 * Parse a journey deep link: `?journey=<slug>&day=<dayNumber>`.
 *
 * DIFF-18: this format is printed on paper as QR codes in the photo book, so it is a frozen public
 * contract shared with the iOS app (`AppInfo.journeyURL` / `AppInfo.JourneyLink`). `day` is a
 * camp's `dayNumber`, not an index. A missing or malformed `day` drops the day and keeps the
 * journey — the overview is a better landing than nothing for a link printed years ago. `day` must
 * be a plain non-negative integer: `parseInt` alone would read `3.5` or `3abc` as day 3.
 */
export function parseJourneyLink(search: string): { journeySlug?: string; day?: number } {
    const params = new URLSearchParams(search);
    const journeySlug = params.get('journey') || undefined;
    const dayParam = params.get('day');
    const day = dayParam !== null && /^\d{1,6}$/.test(dayParam) ? Number(dayParam) : undefined;
    return { journeySlug, day };
}

/**
 * The journey a deep link names. An exact id or slug match always wins over a loose one: the old
 * partial match alone resolved `?journey=kilimanjaro` to whichever of `kilimanjaro` and
 * `kilimanjaro-2` came first in the list, so a printed link could open someone else's journey.
 * The loose match (id or name containing the value, case-insensitive) is kept as a fallback for
 * hand-typed links.
 */
export function findJourneyForLink<T extends Pick<TrekConfig, 'id' | 'slug' | 'name'>>(
    treks: readonly T[],
    journeySlug: string
): T | undefined {
    const wanted = journeySlug.toLowerCase();
    return (
        treks.find(t => t.id === journeySlug || t.slug === journeySlug) ??
        treks.find(t => t.id.toLowerCase() === wanted || t.slug?.toLowerCase() === wanted) ??
        treks.find(t => t.name.toLowerCase() === wanted) ??
        treks.find(t => t.id.toLowerCase().includes(wanted) || t.name.toLowerCase().includes(wanted))
    );
}

// Bottom sheet snap points
export type SheetSnapPoint = 'minimized' | 'half' | 'expanded';

// Content modes for the bottom sheet
export type ContentMode = 'day' | 'photos' | 'stats' | 'info';

interface UseTrekDataReturn {
    // State
    view: ViewMode;
    selectedTrek: TrekConfig | null;
    selectedCamp: Camp | null;
    trekData: TrekData | null;
    extendedStats: ExtendedStats | null;
    elevationProfile: ElevationProfile | null;
    loading: boolean;
    /**
     * DIFF-20: the `?journey=` value when the link names no journey this visitor can see — a private
     * journey for a signed-out visitor, or one not shared with this Apple ID. null otherwise, and
     * null while journeys are still loading so the card never flashes before the match.
     */
    unmatchedJourneySlug: string | null;

    // Sheet state (Find My redesign)
    sheetSnapPoint: SheetSnapPoint;
    activeMode: ContentMode;

    // Edit mode
    editMode: boolean;
    setEditMode: (mode: boolean) => void;
    toggleEditMode: () => void;

    // Setters
    setView: (view: ViewMode) => void;
    setSheetSnapPoint: (snap: SheetSnapPoint) => void;
    setActiveMode: (mode: ContentMode) => void;

    // Handlers
    selectTrek: (trek: TrekConfig) => void;
    handleExplore: () => void;
    handleBackToGlobe: () => void;
    handleBackToSelection: () => void;
    handleBackToOverview: () => void;
    handleCampSelect: (camp: Camp) => void;
}

/**
 * Manage trek selection state and computed data
 */
export function useTrekData(): UseTrekDataReturn {
    const { treks, trekDataMap, loading } = useJourneys();

    const [view, setViewState] = useState<ViewMode>('globe');
    const [selectedTrek, setSelectedTrek] = useState<TrekConfig | null>(null);
    const [selectedCamp, setSelectedCamp] = useState<Camp | null>(null);

    // Sheet state for Find My redesign
    const [sheetSnapPoint, setSheetSnapPoint] = useState<SheetSnapPoint>('half');
    const [activeMode, setActiveMode] = useState<ContentMode>('day');

    // Edit mode state
    const [editMode, setEditMode] = useState(false);
    const toggleEditMode = useCallback(() => setEditMode(prev => !prev), []);

    // Use transition for view changes to prevent blocking the map surface's animations
    const [, startTransition] = useTransition();

    // Track if URL params have been processed
    const urlParamsProcessed = useRef(false);

    // Auto-select journey from URL parameters (e.g., ?journey=kilimanjaro&day=3)
    // When ?journey= is provided, automatically skip to trek view (no Start button)
    useEffect(() => {
        if (urlParamsProcessed.current || loading || treks.length === 0) return;

        const { journeySlug, day } = parseJourneyLink(window.location.search);
        if (!journeySlug) return;

        const trek = findJourneyForLink(treks, journeySlug);

        if (trek) {
            urlParamsProcessed.current = true;
            setSelectedTrek(trek);

            // Always go directly to trek view (skip "Start" button)
            startTransition(() => {
                setViewState('trek');
            });

            // Select specific day if provided
            if (day !== undefined) {
                const trekData = trekDataMap[trek.id];
                if (trekData) {
                    const camp = trekData.camps.find(c => c.dayNumber === day);
                    if (camp) {
                        setSelectedCamp(camp);
                    }
                }
            }
        }
    }, [loading, treks, trekDataMap, startTransition]);

    // DIFF-20: a link whose journey is not among those this visitor can see. Computed rather than set in
    // the effect above, which returns early on an empty list — and an empty list is exactly what a
    // signed-out visitor gets when nothing is published, the case this exists for.
    const unmatchedJourneySlug = useMemo(() => {
        if (loading) return null;
        const { journeySlug } = parseJourneyLink(window.location.search);
        if (!journeySlug) return null;
        return findJourneyForLink(treks, journeySlug) ? null : journeySlug;
    }, [loading, treks]);

    // Wrap setView in startTransition for smooth camera animations
    const setView = useCallback((newView: ViewMode) => {
        startTransition(() => {
            setViewState(newView);
        });
    }, []);

    // Get trek data for selected trek
    const trekData = selectedTrek ? trekDataMap[selectedTrek.id] || null : null;

    // Memoized stats and elevation profile
    const { extendedStats, elevationProfile } = useMemo(() => {
        if (!trekData) return { extendedStats: null, elevationProfile: null };
        return {
            extendedStats: calculateStats(trekData),
            elevationProfile: generateElevationProfile(trekData.route?.coordinates, trekData.camps)
        };
    }, [trekData]);

    // Handle explore button click - show full journey overview first
    const handleExplore = useCallback(() => {
        if (!selectedTrek) return;
        // Don't select a camp - show full journey overview
        // User can then select a specific day from the nav pill
        setSelectedCamp(null);
        setView('trek');
    }, [selectedTrek, setView]);

    // Handle back to globe view
    const handleBackToGlobe = useCallback(() => {
        setView('globe');
        setSelectedTrek(null);
        setSelectedCamp(null);
    }, [setView]);

    // Handle back to trek selection (deselect trek)
    const handleBackToSelection = useCallback(() => {
        setSelectedTrek(null);
        setSelectedCamp(null);
    }, []);

    // Handle back to overview (deselect camp but stay in trek view)
    const handleBackToOverview = useCallback(() => {
        setSelectedCamp(null);
    }, []);

    // Handle camp selection (toggle)
    const handleCampSelect = useCallback((camp: Camp) => {
        setSelectedCamp(prev => prev?.id === camp.id ? null : camp);
    }, []);

    // Select a trek - if already selected, explore it
    const selectTrek = useCallback((trek: TrekConfig) => {
        if (selectedTrek?.id === trek.id) {
            // Clicking on already-selected trek opens it
            setView('trek');
        } else {
            setSelectedTrek(trek);
            setSelectedCamp(null);
        }
    }, [selectedTrek, setView]);

    return {
        // State
        view,
        selectedTrek,
        selectedCamp,
        trekData,
        extendedStats,
        elevationProfile,
        loading,
        unmatchedJourneySlug,

        // Sheet state (Find My redesign)
        sheetSnapPoint,
        activeMode,

        // Edit mode
        editMode,
        setEditMode,
        toggleEditMode,

        // Setters
        setView,
        setSheetSnapPoint,
        setActiveMode,

        // Handlers
        selectTrek,
        handleExplore,
        handleBackToGlobe,
        handleBackToSelection,
        handleBackToOverview,
        handleCampSelect
    };
}
