public with sharing class LeadQualifierController {

    public class LeadQualifierException extends Exception {}

    public class QualificationResult {
        @AuraEnabled public String score;
        @AuraEnabled public Integer fitScore;
        @AuraEnabled public String seniority;
        @AuraEnabled public String budget;
        @AuraEnabled public String reason;
        @AuraEnabled public String outreach;
        @AuraEnabled public String company;
        @AuraEnabled public String country;
        @AuraEnabled public String industry;
        @AuraEnabled public String enrichmentSource;
        @AuraEnabled public List<String> signals;
        @AuraEnabled public Boolean savedToLead;
        @AuraEnabled public String taskId;
        @AuraEnabled public String scoreHistoryId;
    }

    private class EnrichmentData {
        public String company  = 'Unknown';
        public String country  = 'Unknown';
        public String industry = 'Unknown';
        public String source   = 'None';
    }

    @TestVisible
    public class GroqAnalysis {
        public String       score;
        public Integer      fitScore;
        public String       seniority;
        public String       budget;
        public String       reason;
        public String       outreach;
        public List<String> signals;
        public Boolean      parsed = false;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PUBLIC ENTRY POINT
    // ─────────────────────────────────────────────────────────────────────────
    @AuraEnabled
    public static QualificationResult qualifyLead(String bioText, String leadId) {

        Lead lead = [
            SELECT Id, Name, Email, Title, Industry, Company,
                   AnnualRevenue, NumberOfEmployees
            FROM Lead WHERE Id = :leadId LIMIT 1
        ];

        EnrichmentData enrichment = enrichCompanyData(lead.Email, lead.Company);
        QualificationResult result = scoreWithGroq(bioText, lead, enrichment);

        try {
            saveResultsToLead(lead, result);
            result.savedToLead = true;
            result.taskId = createFollowUpTask(lead, result);
        } catch (Exception e) {
            System.debug('Save/task error: ' + e.getMessage());
        }

        try {
            result.scoreHistoryId = saveScoreHistory(lead.Id, result, bioText);
        } catch (Exception e) {
            System.debug('Score history error: ' + e.getMessage());
        }

        return result;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // HUNTER.IO ENRICHMENT
    // FIX: Hunter uses ?api_key= as a QUERY PARAM, NOT a header.
    //      Direct URL used so no Named Credential strips our request.
    //      Add https://api.hunter.io to Remote Site Settings.
    // ─────────────────────────────────────────────────────────────────────────
    private static EnrichmentData enrichCompanyData(String email, String companyName) {

        EnrichmentData data = new EnrichmentData();

        if (String.isBlank(email) || !email.contains('@')) {
            data.company = String.isBlank(companyName) ? 'Unknown' : companyName;
            return data;
        }

        String domain = email.split('@')[1];

        try {
            HttpRequest req = new HttpRequest();

            // KEY goes in the URL — Hunter does NOT accept header-based auth
            req.setEndpoint(
                'https://api.hunter.io/v2/domain-search'
                + '?domain='  + EncodingUtil.urlEncode(domain, 'UTF-8')
                + '&api_key=' + '9f250631ce0a6184945eb57033ec01480217c131'
            );
            req.setMethod('GET');
            req.setTimeout(10000);

            HttpResponse res = new Http().send(req);

            System.debug('Hunter status: ' + res.getStatusCode());
            System.debug('Hunter body:   ' + res.getBody().left(500));

            if (res.getStatusCode() == 200) {
                Map<String, Object> root =
                    (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                Map<String, Object> apiData =
                    (Map<String, Object>) root.get('data');

                if (apiData != null) {
                    data.company  = (String) apiData.get('organization');
                    data.country  = (String) apiData.get('country');
                    data.industry = (String) apiData.get('industry');
                    data.source   = 'Hunter.io';
                }
            }
        } catch (Exception e) {
            System.debug('Hunter error: ' + e.getMessage());
        }

        // Always fall back to the Lead's own company name if Hunter returned nothing
        if (String.isBlank(data.company) || data.company == 'null') {
            data.company = String.isBlank(companyName) ? 'Unknown' : companyName;
        }

        return data;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // GROQ SCORING
    
    
    
    
    // ─────────────────────────────────────────────────────────────────────────
    private static QualificationResult scoreWithGroq(
        String bioText, Lead lead, EnrichmentData enrichment
    ) {
        String prompt =
            'You are a B2B sales AI. Analyze this lead bio and return ONLY valid JSON.\n\n' +
            'Bio: ' + bioText + '\n' +
            'Lead title: '    + (lead.Title    ?? 'Unknown') + '\n' +
            'Lead industry: ' + (lead.Industry ?? 'Unknown') + '\n' +
            'Company: '       + enrichment.company + '\n\n' +
            'Return ONLY this JSON with no markdown fences:\n' +
            '{\n' +
            '  "score": "Hot" or "Warm" or "Cold",\n' +
            '  "fitScore": 0-100,\n' +
            '  "seniority": "C-Suite" or "VP-Level" or "Director" or "Manager" or "IC",\n' +
            '  "budget": "High" or "Medium" or "Low",\n' +
            '  "reason": "2-sentence explanation",\n' +
            '  "outreach": "Personalized 2-sentence outreach message",\n' +
            '  "signals": ["signal 1", "signal 2", "signal 3"]\n' +
            '}';

        Map<String, Object> requestBody = new Map<String, Object>{
    'model' => 'llama-3.3-70b-versatile',
    'temperature' => 0.2,
    'max_tokens' => 500,
    'messages' => new List<Object>{
        new Map<String, Object>{
            'role' => 'user',
            'content' => prompt
        }
    }
};
        
        try {
            HttpRequest req = new HttpRequest();

req.setEndpoint('https://api.groq.com/openai/v1/chat/completions');
req.setMethod('POST');

req.setHeader('Content-Type', 'application/json');
req.setHeader('Authorization', 'YOUR_API_KEY_HERE'); // ← replace with your Groq API key

req.setTimeout(30000);
req.setBody(JSON.serialize(requestBody));

HttpResponse res = new Http().send(req);

System.debug('Groq status: ' + res.getStatusCode());
System.debug('Groq body: ' + res.getBody());

if (res.getStatusCode() == 200) {
    GroqAnalysis g = parseGroqResponse(res.getBody());
    if (g != null && g.parsed) {
        return buildResultFromGroq(g, enrichment);
    }

            } else {
                System.debug('Groq non-200: ' + res.getStatusCode() + ' — ' + res.getBody());
            }

        } catch (Exception e) {
            System.debug('Groq callout error: ' + e.getMessage());
        }

        // Only reaches here if Groq completely fails
        return scoreRuleBased(bioText, lead, enrichment);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PARSE GROQ JSON RESPONSE
    // ─────────────────────────────────────────────────────────────────────────
    @TestVisible
    static GroqAnalysis parseGroqResponse(String responseBody) {

        GroqAnalysis result = new GroqAnalysis();

        try {
            Map<String, Object> root =
                (Map<String, Object>) JSON.deserializeUntyped(responseBody);

            List<Object> choices = (List<Object>) root.get('choices');
            if (choices == null || choices.isEmpty()) return result;

            Map<String, Object> firstChoice = (Map<String, Object>) choices[0];
            Map<String, Object> message     = (Map<String, Object>) firstChoice.get('message');
            String content = (String) message.get('content');

            // Strip markdown fences if model wrapped the JSON
            content = content
                .replace('```json', '')
                .replace('```',     '')
                .trim();

            Map<String, Object> parsed =
                (Map<String, Object>) JSON.deserializeUntyped(content);

            result.score    = (String)  parsed.get('score');
            result.fitScore = Integer.valueOf(String.valueOf(parsed.get('fitScore')));
            result.seniority = (String) parsed.get('seniority');
            result.budget    = (String) parsed.get('budget');
            result.reason    = (String) parsed.get('reason');
            result.outreach  = (String) parsed.get('outreach');

            List<Object> rawSignals = (List<Object>) parsed.get('signals');
            if (rawSignals != null) {
                result.signals = new List<String>();
                for (Object s : rawSignals) {
                    result.signals.add((String) s);
                }
            }

            result.parsed = true;

        } catch (Exception e) {
            System.debug('parseGroqResponse error: ' + e.getMessage());
        }

        return result;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // BUILD RESULT FROM GROQ OUTPUT
    // ─────────────────────────────────────────────────────────────────────────
    private static QualificationResult buildResultFromGroq(
        GroqAnalysis g, EnrichmentData enrichment
    ) {
        QualificationResult r = new QualificationResult();
        r.score            = g.score;
        r.fitScore         = g.fitScore;
        r.seniority        = g.seniority;
        r.budget           = g.budget;
        r.reason           = g.reason;
        r.outreach         = g.outreach;
        r.signals          = g.signals;
        r.company          = enrichment.company;
        r.country          = enrichment.country;
        r.industry         = enrichment.industry;
        r.enrichmentSource = enrichment.source;
        return r;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // RULE-BASED FALLBACK (used only when Groq is unreachable)
    // ─────────────────────────────────────────────────────────────────────────
    private static QualificationResult scoreRuleBased(
        String bioText, Lead lead, EnrichmentData enrichment
    ) {
        QualificationResult r = new QualificationResult();
        String text = bioText != null ? bioText.toLowerCase() : '';

        if (text.contains('vp') || text.contains('director') || text.contains('ceo') || text.contains('cto')) {
            r.score    = 'Hot';
            r.fitScore = 80;
            r.seniority = 'VP-Level';
            r.reason   = 'Decision-maker detected via keyword fallback scoring.';
            r.outreach = 'Hi, I noticed your leadership role — I would love to show you how we help teams like yours.';
            r.signals  = new List<String>{ 'Leadership title detected', 'Decision-making authority likely' };
        } else if (text.contains('manager') || text.contains('engineer') || text.contains('developer')) {
            r.score    = 'Warm';
            r.fitScore = 55;
            r.seniority = 'Manager';
            r.reason   = 'Technical or mid-level role detected via fallback scoring.';
            r.outreach = 'Hi, I see you work in a technical capacity — here is how our platform can save your team time.';
            r.signals  = new List<String>{ 'Technical role detected', 'Potential influencer' };
        } else {
            r.score    = 'Cold';
            r.fitScore = 30;
            r.seniority = 'IC';
            r.reason   = 'Insufficient signals for confident scoring.';
            r.outreach = 'Hi, I would love to learn more about your work and how we might help.';
            r.signals  = new List<String>{ 'Limited information available' };
        }

        r.budget           = 'Unknown';
        r.company          = enrichment.company;
        r.country          = enrichment.country;
        r.industry         = enrichment.industry;
        r.enrichmentSource = 'Fallback rule engine';
        return r;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // SALESFORCE WRITES
    // ─────────────────────────────────────────────────────────────────────────
    private static void saveResultsToLead(Lead lead, QualificationResult result) {
        lead.Rating      = result.score;
        lead.Description = result.reason;
        update lead;
    }

    private static String createFollowUpTask(Lead lead, QualificationResult result) {
        Task t = new Task(
            WhoId   = lead.Id,
            Subject = 'Follow up — ' + result.score + ' lead (fit: ' + result.fitScore + '/100)',
            Status  = 'Not Started',
            Priority = result.score == 'Hot' ? 'High' : 'Normal'
        );
        insert t;
        return t.Id;
    }

    private static String saveScoreHistory(
        String leadId, QualificationResult result, String bioText
    ) {
        Lead_Score__c record = new Lead_Score__c(
            Lead__c       = leadId,
            Score_Label__c = result.score,
            Fit_Score__c  = result.fitScore,
            Bio_Snippet__c = bioText != null ? bioText.left(255) : '',
            Seniority__c  = result.seniority,
            Budget__c     = result.budget,
            Source__c     = result.enrichmentSource,
            Signals__c    = result.signals != null ? String.join(result.signals, ', ') : ''
        );
        insert record;
        return record.Id;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // QUERY HISTORY
    // ─────────────────────────────────────────────────────────────────────────
    @AuraEnabled(cacheable=true)
    public static List<Lead_Score__c> getScoreHistory(String leadId) {
        return [
            SELECT Id, Score_Label__c, Fit_Score__c, CreatedDate,
                   Seniority__c, Budget__c, Source__c, Signals__c
            FROM Lead_Score__c
            WHERE Lead__c = :leadId
            ORDER BY CreatedDate DESC
            LIMIT 10
        ];
    }
}