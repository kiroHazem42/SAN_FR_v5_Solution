/**
 * Full Read Alliance Summary: the "your summary is ready" pop-up, opened by sanFrReadyNotifier.
 * Closes with { action: 'open', contractFileId } (open the Contract File) or { action: 'close' }.
 */
import { api } from 'lwc';
import LightningModal from 'lightning/modal';

export default class SanFrReadyModal extends LightningModal {
    @api items = [];
    copiedId;

    get rows() {
        return (this.items || []).map((i) => {
            const total = i.documentsTotal;
            const read = i.documentsRead;
            let counts = '';
            if (total !== null && total !== undefined && read !== null && read !== undefined) {
                counts = `${read} of ${total} documents read in full` + (total > read ? `, ${total - read} could not be read` : '');
            }
            return {
                ...i,
                title: i.allianceName ? `${i.contractFileCode} · ${i.allianceName}` : i.contractFileCode,
                counts,
                copyLabel: this.copiedId === i.requestId ? 'Copied' : 'Copy'
            };
        });
    }

    get first() {
        return (this.items || [])[0] || {};
    }

    get heading() {
        return (this.items || []).length > 1 ? 'Your Alliance Summaries are ready' : 'Your Alliance Summary is ready';
    }

    async handleCopy(event) {
        const id = event.currentTarget.dataset.id;
        const text = event.currentTarget.dataset.text;
        try {
            await navigator.clipboard.writeText(text);
            this.copiedId = id;
        } catch (e) {
            this.copiedId = undefined;
        }
    }

    handleOpen() {
        this.close({ action: 'open', contractFileId: this.first.contractFileId });
    }

    handleOk() {
        this.close({ action: 'close' });
    }
}
