import { render, screen, fireEvent } from '@testing-library/react';
import { describe, it, expect, vi } from 'vitest';
import { PrivateJourneyNotice } from './PrivateJourneyNotice';

// DIFF-20: what a link to a journey the visitor cannot see shows instead of a bare globe.
describe('PrivateJourneyNotice', () => {
    it('tells a signed-out visitor the journey is private and offers sign-in', () => {
        const onSignIn = vi.fn();
        render(<PrivateJourneyNotice signedIn={false} onSignIn={onSignIn} onDismiss={() => {}} />);
        expect(screen.getByRole('dialog', { name: 'This journey is private' })).not.toBeNull();
        expect(screen.getByText(/open this link on an iPhone with Akashic/)).not.toBeNull();
        fireEvent.click(screen.getByRole('button', { name: 'Sign in' }));
        expect(onSignIn).toHaveBeenCalledTimes(1);
    });

    it('tells a signed-in visitor it is not shared with them, with no sign-in button', () => {
        render(<PrivateJourneyNotice signedIn={true} onSignIn={() => {}} onDismiss={() => {}} />);
        expect(screen.getByRole('dialog', { name: 'This journey isn’t shared with you' })).not.toBeNull();
        expect(screen.queryByRole('button', { name: 'Sign in' })).toBeNull();
    });

    it('can be dismissed back to the globe', () => {
        const onDismiss = vi.fn();
        render(<PrivateJourneyNotice signedIn={false} onSignIn={() => {}} onDismiss={onDismiss} />);
        fireEvent.click(screen.getByRole('button', { name: 'Show the globe' }));
        expect(onDismiss).toHaveBeenCalledTimes(1);
    });
});
