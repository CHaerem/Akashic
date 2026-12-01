import { describe, it, expect, vi, beforeEach } from 'vitest';
import { renderHook, act } from '@testing-library/react';
import { useTrekData, parseJourneyLink, findJourneyForLink } from './useTrekData';
import type { TrekConfig, Camp, TrekData } from '../types/trek';

// Mock data
const mockTrekDataMap: Record<string, TrekData> = {
    'kilimanjaro': {
        id: 'kilimanjaro',
        uuid: '00000000-0000-4000-8000-000000000001',
        name: 'Kilimanjaro',
        country: 'Tanzania',
        description: 'Test description',
        dateStarted: '2024-10-01',
        camps: [
            {
                id: 'camp1',
                name: 'Base Camp',
                dayNumber: 1,
                elevation: 2700,
                coordinates: [37.35, -3.06],
                elevationGainFromPrevious: 500,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp'
            },
            {
                id: 'camp2',
                name: 'High Camp',
                dayNumber: 2,
                elevation: 3500,
                coordinates: [37.36, -3.07],
                elevationGainFromPrevious: 800,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp 2'
            }
        ],
        stats: {
            duration: 8,
            totalDistance: 70,
            totalElevationGain: 3800,
            highestPoint: { name: 'Uhuru Peak', elevation: 5895 }
        },
        route: {
            type: 'LineString',
            coordinates: [
                [37.0, -3.0, 1800],
                [37.1, -3.1, 2500],
                [37.2, -3.2, 3500],
                [37.3, -3.3, 4500],
                [37.35, -3.35, 5895]
            ]
        }
    },
    'mount-kenya': {
        id: 'mount-kenya',
        uuid: '00000000-0000-4000-8000-000000000002',
        name: 'Mount Kenya',
        country: 'Kenya',
        description: 'Test description',
        dateStarted: '2024-11-01',
        camps: [],
        stats: {
            duration: 5,
            totalDistance: 40,
            totalElevationGain: 2500,
            highestPoint: { name: 'Batian Peak', elevation: 5199 }
        },
        route: { type: 'LineString', coordinates: [] }
    }
};

// Mock the JourneysContext
vi.mock('../contexts/JourneysContext', () => ({
    useJourneys: () => ({
        treks: [],
        trekDataMap: mockTrekDataMap,
        loading: false,
        error: null,
        refetch: vi.fn()
    })
}));

describe('useTrekData hook', () => {
    beforeEach(() => {
        vi.clearAllMocks();
    });

    describe('initial state', () => {
        it('starts with globe view', () => {
            const { result } = renderHook(() => useTrekData());
            expect(result.current.view).toBe('globe');
        });

        it('starts with no selected trek', () => {
            const { result } = renderHook(() => useTrekData());
            expect(result.current.selectedTrek).toBeNull();
        });

        it('starts with no selected camp', () => {
            const { result } = renderHook(() => useTrekData());
            expect(result.current.selectedCamp).toBeNull();
        });

        it('has null trekData when no trek selected', () => {
            const { result } = renderHook(() => useTrekData());
            expect(result.current.trekData).toBeNull();
        });
    });

    describe('selectTrek', () => {
        it('selects a trek', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            expect(result.current.selectedTrek).toEqual(mockTrek);
        });

        it('loads trek data when trek is selected', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            expect(result.current.trekData).not.toBeNull();
            expect(result.current.trekData!.id).toBe('kilimanjaro');
        });

        it('clears selected camp when selecting new trek', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };
            const mockCamp: Camp = {
                id: 'camp1',
                name: 'Camp 1',
                dayNumber: 1,
                elevation: 2700,
                coordinates: [37.35, -3.06],
                elevationGainFromPrevious: 500,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            act(() => {
                result.current.handleCampSelect(mockCamp);
            });

            expect(result.current.selectedCamp).toEqual(mockCamp);

            act(() => {
                result.current.selectTrek({
                    id: 'mount-kenya',
                    name: 'Mount Kenya',
                    country: 'Kenya',
                    elevation: '4,985m',
                    lat: -0.1521,
                    lng: 37.3084,
                    preferredBearing: 0,
                    preferredPitch: 60,
                    slug: 'mount-kenya'
                });
            });

            expect(result.current.selectedCamp).toBeNull();
        });
    });

    describe('handleExplore', () => {
        it('switches to trek view when trek is selected', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            act(() => {
                result.current.handleExplore();
            });

            expect(result.current.view).toBe('trek');
        });

        it('does nothing when no trek is selected', () => {
            const { result } = renderHook(() => useTrekData());

            act(() => {
                result.current.handleExplore();
            });

            expect(result.current.view).toBe('globe');
        });
    });

    describe('handleBackToGlobe', () => {
        it('switches to globe view', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            act(() => {
                result.current.handleExplore();
            });

            expect(result.current.view).toBe('trek');

            act(() => {
                result.current.handleBackToGlobe();
            });

            expect(result.current.view).toBe('globe');
        });

        it('clears selected trek and camp', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            act(() => {
                result.current.handleBackToGlobe();
            });

            expect(result.current.selectedTrek).toBeNull();
            expect(result.current.selectedCamp).toBeNull();
        });
    });

    describe('handleBackToSelection', () => {
        it('clears trek selection but stays on globe view', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            expect(result.current.selectedTrek).not.toBeNull();

            act(() => {
                result.current.handleBackToSelection();
            });

            expect(result.current.selectedTrek).toBeNull();
            expect(result.current.view).toBe('globe');
        });
    });

    describe('handleCampSelect', () => {
        it('selects a camp', () => {
            const { result } = renderHook(() => useTrekData());
            const mockCamp: Camp = {
                id: 'camp1',
                name: 'Base Camp',
                dayNumber: 1,
                elevation: 2700,
                coordinates: [37.35, -3.06],
                elevationGainFromPrevious: 500,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp'
            };

            act(() => {
                result.current.handleCampSelect(mockCamp);
            });

            expect(result.current.selectedCamp).toEqual(mockCamp);
        });

        it('deselects camp when clicking same camp', () => {
            const { result } = renderHook(() => useTrekData());
            const mockCamp: Camp = {
                id: 'camp1',
                name: 'Base Camp',
                dayNumber: 1,
                elevation: 2700,
                coordinates: [37.35, -3.06],
                elevationGainFromPrevious: 500,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp'
            };

            act(() => {
                result.current.handleCampSelect(mockCamp);
            });

            expect(result.current.selectedCamp).toEqual(mockCamp);

            act(() => {
                result.current.handleCampSelect(mockCamp);
            });

            expect(result.current.selectedCamp).toBeNull();
        });

        it('switches to different camp', () => {
            const { result } = renderHook(() => useTrekData());
            const camp1: Camp = {
                id: 'camp1',
                name: 'Base Camp',
                dayNumber: 1,
                elevation: 2700,
                coordinates: [37.35, -3.06],
                elevationGainFromPrevious: 500,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp 1'
            };
            const camp2: Camp = {
                id: 'camp2',
                name: 'High Camp',
                dayNumber: 2,
                elevation: 3500,
                coordinates: [37.36, -3.07],
                elevationGainFromPrevious: 800,
                elevationLossFromPrevious: 0,
                dayDistance: 0,
                notes: 'Test camp 2'
            };

            act(() => {
                result.current.handleCampSelect(camp1);
            });

            act(() => {
                result.current.handleCampSelect(camp2);
            });

            expect(result.current.selectedCamp).toEqual(camp2);
        });
    });

    describe('computed values', () => {
        it('computes extendedStats when trek is selected', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            expect(result.current.extendedStats).not.toBeNull();
            expect(result.current.extendedStats!.avgDailyDistance).toBeDefined();
            expect(result.current.extendedStats!.maxDailyGain).toBeDefined();
        });

        it('computes elevationProfile when trek is selected', () => {
            const { result } = renderHook(() => useTrekData());
            const mockTrek: TrekConfig = {
                id: 'kilimanjaro',
                name: 'Kilimanjaro',
                country: 'Tanzania',
                elevation: '5,895m',
                lat: -3.0674,
                lng: 37.3556,
                preferredBearing: 180,
                preferredPitch: 60,
                slug: 'kilimanjaro'
            };

            act(() => {
                result.current.selectTrek(mockTrek);
            });

            expect(result.current.elevationProfile).not.toBeNull();
            expect(result.current.elevationProfile!.linePath).toBeDefined();
            expect(result.current.elevationProfile!.areaPath).toBeDefined();
        });

        it('returns null computed values when no trek selected', () => {
            const { result } = renderHook(() => useTrekData());

            expect(result.current.extendedStats).toBeNull();
            expect(result.current.elevationProfile).toBeNull();
        });
    });
});

// DIFF-18: the day deep link is printed on paper, so these pin the literal strings the iOS app builds
// (`AppInfo.journeyURL`, pinned in `DayDeepLinkTests` on the native side).
describe('journey deep link', () => {
    describe('parseJourneyLink', () => {
        it('reads the printed day link exactly', () => {
            expect(parseJourneyLink('?journey=mount-kenya&day=3')).toEqual({ journeySlug: 'mount-kenya', day: 3 });
        });

        it('reads the plain share link without a day', () => {
            expect(parseJourneyLink('?journey=mount-kenya')).toEqual({ journeySlug: 'mount-kenya', day: undefined });
        });

        it('does not care about parameter order or extra tags', () => {
            expect(parseJourneyLink('?utm_source=print&day=3&journey=mount-kenya'))
                .toEqual({ journeySlug: 'mount-kenya', day: 3 });
        });

        it('accepts day 0', () => {
            expect(parseJourneyLink('?journey=x&day=0').day).toBe(0);
        });

        it.each(['', 'three', '-1', '3.5', '3abc', '9999999999'])('drops a malformed day (%s) and keeps the journey', raw => {
            expect(parseJourneyLink(`?journey=mount-kenya&day=${raw}`))
                .toEqual({ journeySlug: 'mount-kenya', day: undefined });
        });

        it('is not a link without a journey', () => {
            expect(parseJourneyLink('?day=3').journeySlug).toBeUndefined();
        });
    });

    describe('findJourneyForLink', () => {
        const trek = (id: string, name: string, slug = id) => ({ id, name, slug });

        it('prefers an exact slug over an earlier partial match', () => {
            const treks = [trek('kilimanjaro-2', 'Kilimanjaro (Lemosho)'), trek('kilimanjaro', 'Kilimanjaro')];
            expect(findJourneyForLink(treks, 'kilimanjaro')?.id).toBe('kilimanjaro');
        });

        it('prefers an exact id over a name containing the value', () => {
            const treks = [trek('kenya-safari', 'Mount Kenya and safari'), trek('mount-kenya', 'Mount Kenya')];
            expect(findJourneyForLink(treks, 'mount-kenya')?.id).toBe('mount-kenya');
        });

        it('matches a slug that differs from the id', () => {
            const treks = [trek('00000000-0000-4000-8000-000000000002', 'Mount Kenya', 'mount-kenya')];
            expect(findJourneyForLink(treks, 'mount-kenya')?.slug).toBe('mount-kenya');
        });

        it('is case-insensitive on the exact tier', () => {
            expect(findJourneyForLink([trek('mount-kenya', 'Mount Kenya')], 'Mount-Kenya')?.id).toBe('mount-kenya');
        });

        it('still falls back to a partial match for hand-typed links', () => {
            expect(findJourneyForLink([trek('mount-kenya', 'Mount Kenya')], 'kenya')?.id).toBe('mount-kenya');
        });

        it('returns nothing when no journey matches', () => {
            expect(findJourneyForLink([trek('mount-kenya', 'Mount Kenya')], 'everest')).toBeUndefined();
        });
    });
});

// DIFF-20: the mocked context has no visible journeys, which is exactly a signed-out visitor holding a
// printed link to a private one.
describe('unmatchedJourneySlug', () => {
    const at = (search: string) => window.history.replaceState({}, '', `/${search}`);

    it('names the slug of a link no visible journey matches', () => {
        at('?journey=mount-kenya&day=3');
        const { result } = renderHook(() => useTrekData());
        expect(result.current.unmatchedJourneySlug).toBe('mount-kenya');
        at('');
    });

    it('is null without a journey link', () => {
        at('');
        const { result } = renderHook(() => useTrekData());
        expect(result.current.unmatchedJourneySlug).toBeNull();
    });
});
