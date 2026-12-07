/**
 * Full Read Alliance Summary, versions 4 and 5: summary card shown INSIDE the agent chat
 * (custom Lightning type c__sanFrSummaryCard, output "summaryCard" of Get Alliance Digest V4 and V5).
 * Version 5 shows it from the first request (asked once), already while the documents are read.
 *
 * 1. READING - spinner and progress while every document is read.
 * 2. WRITING - spinner while code writes the 12 sections (one model call per section, layout by code).
 * 3. READY   - the spinner is removed and the Alliance Summary appears in the card (HTML built by code), with Copy.
 * 4. STALE   - new documents were filed meanwhile: the user asks the agent again.
 * The card refreshes itself every 10 seconds (SAN_FR_SummaryController.poll) until the summary is shown.
 */
import { LightningElement, api } from 'lwc';
import poll from '@salesforce/apex/SAN_FR_SummaryController.poll';

const POLL_MS = 10000;
const MAX_POLLS = 400; // about one hour
const VALUE_WAIT_MS = 1000;
const MAX_VALUE_WAITS = 30;

export default class SanFrSummaryCard extends LightningElement {
    @api value;
    live;
    html;
    markdown;
    polls = 0;
    waitsForValue = 0;
    copied = false;
    collapsed = false;
    timer;

    connectedCallback() {
        this.refresh();
    }

    disconnectedCallback() {
        clearTimeout(this.timer);
    }

    get card() {
        return this.live || this.value || {};
    }

    get state() {
        return this.card.state || 'READING';
    }

    get code() {
        return this.card.contractFileCode || 'the alliance';
    }

    get isReady() {
        return this.state === 'READY' && !!this.html;
    }

    get isStale() {
        return this.state === 'STALE';
    }

    get isBusy() {
        return !this.isReady && !this.isStale;
    }

    get isReading() {
        return this.state === 'READING';
    }

    get title() {
        if (this.isReady) {
            return `Alliance Summary · ${this.code}`;
        }
        if (this.isStale) {
            return `New documents were filed on ${this.code}`;
        }
        return this.isReading ? `Reading every document of ${this.code}` : `Writing the Alliance Summary of ${this.code}`;
    }

    get subtitle() {
        return this.card.allianceName || '';
    }

    get progressValue() {
        if (this.isReading) {
            return this.card.percent || 0;
        }
        const total = this.card.sectionsTotal || 12;
        return Math.round(((this.card.sectionsDone || 0) * 100) / total);
    }

    get progressText() {
        const c = this.card;
        if (this.isReading) {
            const minutes = c.minutesLeft === 1 ? '1 minute' : `${c.minutesLeft || 1} minutes`;
            return `${c.partsDone || 0} of ${c.partsTotal || 0} parts read (${c.percent || 0}%) · about ${minutes} left`;
        }
        return `Every document is read · ${c.sectionsDone || 0} of ${c.sectionsTotal || 12} sections written`;
    }

    get statusText() {
        if (this.isStale) {
            return this.card.message;
        }
        return 'Please stay in this chat: the full Alliance Summary will appear in this card as soon as it is ready.';
    }

    get copyLabel() {
        return this.copied ? 'Copied' : 'Copy';
    }

    get toggleLabel() {
        return this.collapsed ? 'Show' : 'Hide';
    }

    get toggleIcon() {
        return this.collapsed ? 'utility:chevrondown' : 'utility:chevronup';
    }

    schedule() {
        clearTimeout(this.timer);
        if (this.isReady || this.isStale || this.polls >= MAX_POLLS) {
            return;
        }
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setTimeout(() => this.refresh(), POLL_MS);
    }

    async refresh() {
        if (!this.card.contractFileId) {
            // The data of the card may arrive just after the card is shown: look again in a moment.
            this.waitsForValue = (this.waitsForValue || 0) + 1;
            if (this.waitsForValue <= MAX_VALUE_WAITS) {
                // eslint-disable-next-line @lwc/lwc/no-async-operation
                this.timer = setTimeout(() => this.refresh(), VALUE_WAIT_MS);
            }
            return;
        }
        this.polls += 1;
        try {
            const view = await poll({ contractFileId: this.card.contractFileId });
            this.live = view.card;
            if (view.html) {
                this.html = view.html;
                this.markdown = view.markdown;
            }
        } catch (e) {
            // Server not reachable now: next poll.
        }
        this.schedule();
    }

    async handleCopy() {
        try {
            await navigator.clipboard.writeText(this.markdown || '');
            this.copied = true;
        } catch (e) {
            this.copied = false;
        }
    }

    handleToggle() {
        this.collapsed = !this.collapsed;
    }
}
