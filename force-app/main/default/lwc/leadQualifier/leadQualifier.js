import { LightningElement, api, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import qualifyLead from '@salesforce/apex/LeadQualifierController.qualifyLead';
import getScoreHistory from '@salesforce/apex/LeadQualifierController.getScoreHistory';
import { refreshApex } from '@salesforce/apex';

export default class LeadQualifier extends LightningElement {

    // ── Public API ──────────────────────────────────────────────────────────
    @api recordId;

    // ── Reactive state ──────────────────────────────────────────────────────
    @track bioText      = '';
    @track result       = null;
    @track isLoading    = false;
    @track loadingStage = 'Initialising…';
    @track activeTab    = 'signals';
    @track errorMessage = null;
    @track scoreHistory = [];

    // Loading stage labels shown to user
    LOADING_STAGES = [
        'Reading bio content…',
        'Enriching company data…',
        'Scoring lead signals…',
        'Saving to Salesforce…',
        'Finalising…'
    ];

    // ── Wire: score history ─────────────────────────────────────────────────
    wiredHistoryResult; // stored for refreshApex
    @wire(getScoreHistory, { leadId: '$recordId' })
    wiredHistory(result) {
        this.wiredHistoryResult = result;
        const { data, error } = result;
        if (data) {
            this.scoreHistory = data.map(h => ({
                ...h,
                formattedDate : this.formatDate(h.CreatedDate),
                barStyle      : `width: ${h.Fit_Score__c}%`,
                barClass      : `history-bar bar-${(h.Score_Label__c || 'cold').toLowerCase()}`,
                labelClass    : `history-label hl-${(h.Score_Label__c || 'cold').toLowerCase()}`
            }));
        }
        if (error) {
            console.error('History wire error', error);
        }
    }

    // ── Input handler ────────────────────────────────────────────────────────
    handleInput(e) {
        this.bioText      = e.target.value;
        this.errorMessage = null;
    }

    // ── Analyze button ───────────────────────────────────────────────────────
    async handleAnalyze() {
        if (!this.bioText || this.bioText.trim().length < 10) {
            this.showToast('Paste a bio first', 'Please enter at least 10 characters.', 'warning');
            return;
        }

        this.isLoading    = true;
        this.result       = null;
        this.errorMessage = null;
        this.activeTab    = 'signals';

        // Animate loading stages
        let stageIndex = 0;
        const stageTimer = setInterval(() => {
            if (stageIndex < this.LOADING_STAGES.length - 1) {
                this.loadingStage = this.LOADING_STAGES[stageIndex++];
            }
        }, 900);

        try {
            const raw = await qualifyLead({
                bioText  : this.bioText,
                leadId   : this.recordId
            });

            clearInterval(stageTimer);
            this.result = raw; // already a QualificationResult object from Apex wire

            // Refresh history
            await this.refreshHistory();

            // Toast based on score
            const toastMap = {
                Hot  : { title: '🔥 Hot lead detected!',   variant: 'success' },
                Warm : { title: '🌤 Warm lead — nurture',  variant: 'warning' },
                Cold : { title: '❄ Cold lead',             variant: 'info'    }
            };
            const t = toastMap[raw.score] || { title: 'Lead scored', variant: 'info' };
            this.showToast(t.title, `Fit score: ${raw.fitScore}/100 · ${raw.seniority}`, t.variant);

        } catch (err) {
            clearInterval(stageTimer);
            const msg = err?.body?.message || err?.message || 'Unknown error occurred.';
            this.errorMessage = msg;
            this.showToast('Qualification failed', msg, 'error');
            console.error('LeadQualifier error:', err);

        } finally {
            this.isLoading = false;
        }
    }

    // ── Refresh wired history after new qualification ─────────────────────────
    async refreshHistory() {
        try {
            // Re-query after save using the wire refresh approach
            // cacheable methods can't be called imperatively;
            // the @wire will auto-refresh on next render cycle
            const data = this.scoreHistory; // keep existing until wire refreshes
            this.scoreHistory = data.map(h => ({
                ...h,
                formattedDate : this.formatDate(h.CreatedDate),
                barStyle      : `width: ${h.Fit_Score__c}%`,
                barClass      : `history-bar bar-${(h.Score_Label__c || 'cold').toLowerCase()}`,
                labelClass    : `history-label hl-${(h.Score_Label__c || 'cold').toLowerCase()}`
            }));
        } catch (e) {
            console.warn('Could not refresh history', e);
        }
    }

    // ── Toast helper ─────────────────────────────────────────────────────────
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    // ── Tab navigation ────────────────────────────────────────────────────────
    showSignals()  { this.activeTab = 'signals';  }
    showOutreach() { this.activeTab = 'outreach'; }
    showReason()   { this.activeTab = 'reason';   }
    showHistory()  { this.activeTab = 'history';  }

    get isSignals()  { return this.activeTab === 'signals';  }
    get isOutreach() { return this.activeTab === 'outreach'; }
    get isReason()   { return this.activeTab === 'reason';   }
    get isHistory()  { return this.activeTab === 'history';  }

    // ── Tab CSS classes ───────────────────────────────────────────────────────
    get tab1Class() { return `tab-btn${this.activeTab === 'signals'  ? ' tab-active' : ''}`; }
    get tab2Class() { return `tab-btn${this.activeTab === 'outreach' ? ' tab-active' : ''}`; }
    get tab3Class() { return `tab-btn${this.activeTab === 'reason'   ? ' tab-active' : ''}`; }
    get tab4Class() { return `tab-btn${this.activeTab === 'history'  ? ' tab-active' : ''}`; }

    // ── Computed properties ───────────────────────────────────────────────────
    get wordCount() {
        return this.bioText.trim()
            ? this.bioText.trim().split(/\s+/).length
            : 0;
    }

    get signalStrengthLabel() {
        const w = this.wordCount;
        if (w === 0)  return 'No input';
        if (w < 20)   return 'Weak signal';
        if (w < 60)   return 'Good signal';
        return 'Strong signal';
    }

    get signalStrengthClass() {
        const w = this.wordCount;
        if (w < 20)  return 'sig-weak';
        if (w < 60)  return 'sig-good';
        return 'sig-strong';
    }

    get analyzeButtonClass() {
        return `analyze-btn${this.isLoading ? ' btn-loading' : ''}`;
    }

    get companyInitials() {
        const c = this.result?.company || '';
        return c.split(' ').map(w => w[0]).join('').toUpperCase().substring(0, 2) || '??';
    }

    get scoreBadgeClass() {
        const s = (this.result?.score || '').toLowerCase();
        return `score-badge badge-${s}`;
    }

    // SVG ring
    get ringDashArray() {
        const circumference = 2 * Math.PI * 32; // r=32
        const score = this.result?.fitScore || 0;
        const filled = (score / 100) * circumference;
        return `${filled.toFixed(1)} ${circumference.toFixed(1)}`;
    }

    get ringStrokeClass() {
        const s = (this.result?.score || '').toLowerCase();
        return `ring-stroke stroke-${s}`;
    }

    get signalItems() {
        return (this.result?.signals || []).map((text, i) => ({ id: i, text }));
    }

    get signalCount() {
        return this.result?.signals?.length || 0;
    }

    get savedStatusText() {
        return this.result?.savedToLead ? 'Yes' : 'No';
    }

    get savedStatusClass() {
        return `mc-value status-${this.result?.savedToLead ? 'yes' : 'no'}`;
    }

    get taskStatusText() {
        return this.result?.taskId ? 'Created' : 'Failed';
    }

    get taskStatusClass() {
        return `mc-value status-${this.result?.taskId ? 'yes' : 'no'}`;
    }

    get urgencyText() {
        if (!this.result) return '';
        return this.result.score === 'Hot'  ? 'Act within 24 hours'  :
               this.result.score === 'Warm' ? 'Follow up this week'  :
                                              'Add to drip sequence';
    }

    get urgencyDotClass() {
        const s = (this.result?.score || '').toLowerCase();
        return `urgency-dot udot-${s}`;
    }

    get hasHistory() {
        return this.scoreHistory && this.scoreHistory.length > 0;
    }

    // ── Utility ───────────────────────────────────────────────────────────────
    formatDate(dateString) {
        if (!dateString) return '';
        return new Date(dateString).toLocaleDateString('en-GB', {
            day: '2-digit', month: 'short', year: 'numeric'
        });
    }
}