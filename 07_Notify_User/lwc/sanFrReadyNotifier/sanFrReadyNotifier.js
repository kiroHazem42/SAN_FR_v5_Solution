/**
 * Full Read Alliance Summary: utility bar component, loaded in the background in the MyAlliance apps.
 * When every document of a Contract File the user asked for is read, it opens the pop-up sanFrReadyModal
 * ("your summary is ready, ask the agent again").
 * Two ways to know, so the pop-up never depends on one channel:
 *  - instant: platform event SAN_FR_Summary_Ready__e (lightning/empApi), filtered on the current user;
 *  - safety net: it asks the server every 30 s while the user waits for a reading, every 2 min otherwise.
 * The server keeps the request NOTIFIED until the pop-up is closed: a user who was away gets it when they come back.
 * Version 5 (ask once): when the summary card is not on screen at the end of the reading, no pop-up: this component
 * sends "Alliance summary for <code>" to the Full Read agent for the user (lightning/accApi), once (claimAutoAsk);
 * the agent answers with the summary card, which writes and shows the summary. If it cannot send, the pop-up opens.
 */
import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { subscribe, unsubscribe, onError, isEmpEnabled } from 'lightning/empApi';
import { open, execute } from 'lightning/accApi';
import USER_ID from '@salesforce/user/Id';
import getInbox from '@salesforce/apex/SAN_FR_ReadyController.getInbox';
import markSeen from '@salesforce/apex/SAN_FR_ReadyController.markSeen';
import claimAutoAsk from '@salesforce/apex/SAN_FR_ReadyController.claimAutoAsk';
import SanFrReadyModal from 'c/sanFrReadyModal';

const CHANNEL = '/event/SAN_FR_Summary_Ready__e';
const POLL_WAITING_MS = 30000;
const POLL_IDLE_MS = 120000;

export default class SanFrReadyNotifier extends NavigationMixin(LightningElement) {
    ready = [];
    waiting = 0;
    streaming = false;
    popupOpen = false;
    shown = new Set();
    subscription;
    timer;

    connectedCallback() {
        this.check();
        this.listen();
    }

    disconnectedCallback() {
        clearTimeout(this.timer);
        if (this.subscription) {
            unsubscribe(this.subscription, () => {});
        }
    }

    get hasReady() {
        return this.ready.length > 0;
    }

    get statusText() {
        if (this.waiting > 0) {
            return this.waiting === 1
                ? 'One Alliance Summary is being prepared: every document is being read. A pop-up will tell you when it is ready.'
                : `${this.waiting} Alliance Summaries are being prepared. A pop-up will tell you when each one is ready.`;
        }
        return this.hasReady ? '' : 'No Alliance Summary is being prepared.';
    }

    async listen() {
        try {
            if (!(await isEmpEnabled())) {
                return;
            }
            onError(() => {
                this.streaming = false;
            });
            this.subscription = await subscribe(CHANNEL, -1, (message) => {
                const payload = message && message.data ? message.data.payload : null;
                if (payload && sameUser(payload.User_Id__c, USER_ID)) {
                    this.check();
                }
            });
            this.streaming = true;
        } catch (e) {
            this.streaming = false; // the polling still works
        }
    }

    async check() {
        clearTimeout(this.timer);
        try {
            const box = await getInbox();
            this.ready = box.ready || [];
            this.waiting = box.waiting || 0;
            const fresh = this.ready.filter((r) => !this.shown.has(r.requestId));
            const popUps = [];
            for (const item of fresh) {
                if (item.autoSummary) {
                    this.shown.add(item.requestId);
                    // eslint-disable-next-line no-await-in-loop
                    if (!(await this.sendToAgent(item, box.agentId))) {
                        popUps.push(item);
                    }
                } else {
                    popUps.push(item);
                }
            }
            if (popUps.length > 0 && !this.popupOpen) {
                await this.popUp(popUps);
            }
        } catch (e) {
            // Server not reachable now: next poll.
        }
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setTimeout(() => this.check(), this.waiting > 0 ? POLL_WAITING_MS : POLL_IDLE_MS);
    }

    async popUp(items) {
        items.forEach((i) => this.shown.add(i.requestId));
        this.popupOpen = true;
        try {
            const result = await SanFrReadyModal.open({ size: 'small', label: 'Alliance Summary ready', items });
            await markSeen({ requestIds: items.map((i) => i.requestId) });
            this.ready = this.ready.filter((r) => !items.some((i) => i.requestId === r.requestId));
            if (result && result.action === 'open' && result.contractFileId) {
                this.openRecord(result.contractFileId);
            }
        } catch (e) {
            // No modal possible here: sticky toast instead (the request stays NOTIFIED until seen).
            const first = items[0];
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Your Alliance Summary is ready',
                    message: `Every document of ${first.contractFileCode} is read. Ask the agent again: "${first.askAgain}".`,
                    variant: 'success',
                    mode: 'sticky'
                })
            );
        } finally {
            this.popupOpen = false;
        }
    }

    /**
     * Version 5: sends the request to the Full Read agent for the user. True when it was sent (here or by another tab);
     * false when it could not be sent (the pop-up then asks the user to ask again).
     */
    async sendToAgent(item, agentId) {
        if (!agentId || !item.askAgain) {
            return false;
        }
        let claimed;
        try {
            claimed = await claimAutoAsk({ requestId: item.requestId });
        } catch (e) {
            return false;
        }
        if (!claimed) {
            return true; // already sent by another tab
        }
        try {
            await open(agentId);
        } catch (e) {
            // The panel may already be open with this agent: send anyway.
        }
        try {
            await execute(item.askAgain, agentId);
            this.ready = this.ready.filter((r) => r.requestId !== item.requestId);
            this.waiting += 1;
            return true;
        } catch (e) {
            return false;
        }
    }

    openRecord(recordId) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId, objectApiName: 'Contract__c', actionName: 'view' }
        });
    }

    handleShow() {
        if (this.hasReady && !this.popupOpen) {
            this.popUp(this.ready);
        }
    }
}

function sameUser(a, b) {
    return !!a && !!b && a.substring(0, 15) === b.substring(0, 15);
}
