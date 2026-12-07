/**
 * Full Read Alliance Summary: reading progress card shown INSIDE the agent chat (custom Lightning type c__sanFrReadingCard,
 * output "readingCard" of Get Alliance Digest). It refreshes itself every 15 seconds until every document is read, then
 * tells the user to ask the agent again (with a copy button for the request).
 */
import { LightningElement, api } from 'lwc';
import getProgress from '@salesforce/apex/SAN_FR_ReadyController.getProgress';

const REFRESH_MS = 15000;
const MAX_REFRESHES = 240; // stop after about one hour

export default class SanFrReadingCard extends LightningElement {
    @api value;
    live;
    copied = false;
    refreshes = 0;
    timer;

    connectedCallback() {
        this.schedule();
    }

    disconnectedCallback() {
        clearTimeout(this.timer);
    }

    get card() {
        return this.live || this.value || {};
    }

    get ready() {
        return this.card.state === 'READY';
    }

    get percent() {
        return this.card.percent || 0;
    }

    get title() {
        return this.ready
            ? `Every document of ${this.card.contractFileCode} is read`
            : `Reading every document of ${this.card.contractFileCode || 'the alliance'}`;
    }

    get subtitle() {
        return this.card.allianceName || '';
    }

    get progressText() {
        const c = this.card;
        if (this.ready) {
            return `${c.partsTotal} of ${c.partsTotal} parts read · ${c.documentsTotal} documents`;
        }
        const minutes = c.minutesLeft === 1 ? '1 minute' : `${c.minutesLeft} minutes`;
        return `${c.partsDone} of ${c.partsTotal} parts read (${this.percent}%) · about ${minutes} left`;
    }

    get iconName() {
        return this.ready ? 'utility:success' : 'utility:sync';
    }

    get iconVariant() {
        return this.ready ? 'success' : '';
    }

    get copyLabel() {
        return this.copied ? 'Copied' : 'Copy';
    }

    schedule() {
        clearTimeout(this.timer);
        if (this.ready || !this.card.contractFileId || this.refreshes >= MAX_REFRESHES) {
            return;
        }
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setTimeout(() => this.refresh(), REFRESH_MS);
    }

    async refresh() {
        this.refreshes += 1;
        try {
            this.live = await getProgress({ contractFileId: this.card.contractFileId });
        } catch (e) {
            // Keep the last values; try again at the next refresh.
        }
        this.schedule();
    }

    async handleCopy() {
        try {
            await navigator.clipboard.writeText(this.card.askAgain);
            this.copied = true;
        } catch (e) {
            this.copied = false;
        }
    }
}
