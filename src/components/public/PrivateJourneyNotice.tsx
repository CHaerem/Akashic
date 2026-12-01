import { Card } from '../ui/card';
import { typography, colors, radius } from '../../styles/liquidGlass';

interface PrivateJourneyNoticeProps {
    /** Whether the visitor is signed in — decides between "sign in" and "not shared with you". */
    signedIn: boolean;
    onSignIn?: () => void;
    onDismiss: () => void;
}

/**
 * What a link to a journey this visitor cannot see says, instead of a bare globe. (DIFF-20)
 *
 * The printed photo book (DIFF-19) puts `?journey=<slug>&day=<n>` on paper as a QR code, and a
 * family's journeys are private unless they choose to publish one. So the commonest reader of a
 * printed code is someone signed out, holding a perfectly good link to a private journey — and
 * before this they landed on an empty rotating Earth, which reads as a broken link in a gift.
 *
 * The card names the situation plainly and offers the two ways in: sign in with the family Apple
 * ID (the page reloads on sign-in with the URL intact, so the journey and the day in it are opened
 * by `useTrekData` as usual), or open the link on an iPhone with Akashic. It never says whether the
 * journey exists: "private" is the honest answer for a journey that is, and costs nothing for a
 * mistyped link.
 */
export function PrivateJourneyNotice({ signedIn, onSignIn, onDismiss }: PrivateJourneyNoticeProps) {
    return (
        <div
            role="dialog"
            aria-modal="false"
            aria-labelledby="private-journey-title"
            style={{
                position: 'fixed',
                inset: 0,
                zIndex: 40,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                padding: 24,
                pointerEvents: 'none',
            }}
        >
            <Card
                variant="elevated"
                className="px-8 py-8 flex flex-col items-center text-center"
                style={{ maxWidth: 340, pointerEvents: 'auto' }}
            >
                <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"
                    strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"
                    style={{ color: colors.text.secondary, marginBottom: 14 }}>
                    <rect x="4" y="11" width="16" height="10" rx="2" />
                    <path d="M8 11V7a4 4 0 0 1 8 0v4" />
                </svg>
                <h1 id="private-journey-title" style={{ ...typography.brand, fontSize: 16, color: colors.text.primary, marginBottom: 10 }}>
                    {signedIn ? 'This journey isn’t shared with you' : 'This journey is private'}
                </h1>
                <p className="text-white/60 light:text-slate-600 text-sm" style={{ marginBottom: 22, lineHeight: 1.5 }}>
                    {signedIn
                        ? 'Only the family it belongs to can open it. Ask them to share it with your Apple ID in Akashic.'
                        : 'Only the family it belongs to can open it. Sign in with the family Apple ID, or open this link on an iPhone with Akashic.'}
                </p>
                {!signedIn && onSignIn && (
                    <button
                        type="button"
                        onClick={onSignIn}
                        style={{
                            padding: '9px 18px',
                            borderRadius: radius.pill,
                            border: `1px solid ${colors.glass.border}`,
                            background: colors.text.primary,
                            color: '#111',
                            fontSize: 13,
                            fontWeight: 600,
                            cursor: 'pointer',
                            marginBottom: 10,
                        }}
                    >
                        Sign in
                    </button>
                )}
                <button
                    type="button"
                    onClick={onDismiss}
                    style={{
                        padding: '6px 12px',
                        border: 'none',
                        background: 'transparent',
                        color: colors.text.secondary,
                        fontSize: 12,
                        cursor: 'pointer',
                    }}
                >
                    Show the globe
                </button>
            </Card>
        </div>
    );
}
