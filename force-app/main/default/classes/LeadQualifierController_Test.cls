/**
 * LeadQualifierController_Test.cls
 * apiVersion: 59.0
 */
@isTest
private class LeadQualifierController_Test {

    // ─── TEST DATA ────────────────────────────────────────────────────────────
    @testSetup
    static void setupData() {
        insert new List<Lead>{
            new Lead(FirstName='Sarah', LastName='Chen',
                     Email='sarah@acmecorp.com', Company='Acme Corp',
                     Title='VP of Engineering', Industry='Technology',
                     AnnualRevenue=15000000, NumberOfEmployees=500),
            new Lead(FirstName='John',  LastName='Smith',
                     Email='john@startup.io',  Company='StartupCo',
                     Title='Senior Developer'),
            new Lead(FirstName='Alex',  LastName='Jones',
                     Email='alex@personal.com', Company='Unknown',
                     Title='Intern'),
            new Lead(FirstName='No',    LastName='Email',
                     Company='Test Co')
        };
    }

    // ─── MOCK: Hunter success then Grok success ───────────────────────────────
    private class MockHunterThenGrok implements HttpCalloutMock {
        private Integer callCount = 0;
        private String  grokScore;
        private Integer grokFit;
        MockHunterThenGrok(String grokScore, Integer grokFit) {
            this.grokScore = grokScore;
            this.grokFit   = grokFit;
        }
        public HttpResponse respond(HttpRequest req) {
            callCount++;
            HttpResponse res = new HttpResponse();
            if (callCount == 1) {
                // Hunter.io
                res.setStatusCode(200);
                res.setBody('{"data":{"organization":"Acme Corp","country":"United States","industry":"SaaS"}}');
            } else {
                // Grok
                res.setStatusCode(200);
                res.setBody(buildGrokResponse(grokScore, grokFit));
            }
            return res;
        }
    }

    // ─── MOCK: Grok only (no Hunter, no email domain) ─────────────────────────
    private class MockGrokOnly implements HttpCalloutMock {
        private String  grokScore;
        private Integer grokFit;
        MockGrokOnly(String grokScore, Integer grokFit) {
            this.grokScore = grokScore;
            this.grokFit   = grokFit;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(buildGrokResponse(grokScore, grokFit));
            return res;
        }
    }

    // ─── MOCK: All API calls fail → rule-based fallback ───────────────────────
    private class MockAllFail implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('{"error":"Internal Server Error"}');
            return res;
        }
    }

    // ─── MOCK: Grok returns bad JSON ──────────────────────────────────────────
    private class MockGrokBadJson implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"choices":[{"message":{"role":"assistant","content":"not valid json at all"}}]}');
            return res;
        }
    }

    // ─── Utility: build Grok-shaped API response string ───────────────────────
    private static String buildGrokResponse(String score, Integer fitScore) {
        String content = '{'
            + '"score":"'   + score    + '",'
            + '"fitScore":' + fitScore + ','
            + '"seniority":"VP-Director",'
            + '"budget":"High",'
            + '"reason":"Strong prospect with decision-making authority.",'
            + '"outreach":"Send personalised executive demo invite.",'
            + '"signals":["Senior decision-making authority","Active buying intent","Industry match"]'
            + '}';
        // Escape inner quotes for embedding in outer JSON string
        return '{"choices":[{"message":{"role":"assistant","content":"'
            + content.replace('"', '\\"') + '"}}]}';
    }

    // ─── TEST 1: Hot lead — Hunter + Grok both succeed ────────────────────────
    @isTest
    static void testHotLeadHunterAndGrok() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockHunterThenGrok('Hot', 82));
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'VP of Engineering evaluating enterprise SaaS. Budget approved. Need a demo this week.',
                lead.Id
            );
        Test.stopTest();

        System.assertEquals('Hot',  r.score,    'Should be Hot');
        System.assertEquals(82,     r.fitScore,  'Fit score should be 82 from Grok');
        System.assert(r.enrichmentSource.contains('Grok'),   'Source should mention Grok');
        System.assert(r.enrichmentSource.contains('Hunter'), 'Source should mention Hunter');
        System.assertEquals(true,   r.savedToLead,           'Should save to Lead');
        System.assertNotEquals(null, r.taskId,                'Task should be created');
        System.assertNotEquals(null, r.scoreHistoryId,        'History record should be created');
        System.assert(!r.signals.isEmpty(),                   'Signals list should not be empty');
        System.assertEquals('Acme Corp', r.company,          'Company should come from Hunter');
    }

    // ─── TEST 2: Warm lead ────────────────────────────────────────────────────
    @isTest
    static void testWarmLead() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'John' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Warm', 55));
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'Senior developer at B2B startup. Evaluating developer tools.',
                lead.Id
            );
        Test.stopTest();

        System.assertEquals('Warm', r.score,   'Should be Warm');
        System.assertEquals(55,     r.fitScore, 'Fit score from Grok should be 55');
    }

    // ─── TEST 3: Cold lead ────────────────────────────────────────────────────
    @isTest
    static void testColdLead() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Alex' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Cold', 18));
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'Just started my career. Interested in learning.',
                lead.Id
            );
        Test.stopTest();

        System.assertEquals('Cold', r.score,    'Should be Cold');
        System.assert(r.fitScore < 45,           'Cold score must be below 45');
    }

    // ─── TEST 4: Grok fails → rule-based fallback ─────────────────────────────
    @isTest
    static void testRuleBasedFallback() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockAllFail());
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'VP of Engineering looking to evaluate SaaS tools with budget approved.',
                lead.Id
            );
        Test.stopTest();

        System.assertNotEquals(null, r.score,    'Rule-based should still produce a score');
        System.assertNotEquals(null, r.fitScore, 'FitScore should be set');
        System.assert(r.enrichmentSource.contains('Rule-based'), 'Source should say Rule-based');
    }

    // ─── TEST 5: Grok bad JSON → rule-based fallback ──────────────────────────
    @isTest
    static void testGrokBadJsonFallback() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokBadJson());
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'Director of Sales at a Series B startup.',
                lead.Id
            );
        Test.stopTest();

        System.assertNotEquals(null, r.score, 'Should fall back gracefully on bad JSON');
    }

    // ─── TEST 6: Empty bio → exception ───────────────────────────────────────
    @isTest
    static void testEmptyBioThrowsException() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];
        Test.startTest();
        try {
            LeadQualifierController.qualifyLead('', lead.Id);
            System.assert(false, 'Should have thrown LeadQualifierException');
        } catch (LeadQualifierController.LeadQualifierException e) {
            System.assert(e.getMessage().contains('empty'), 'Message should say empty');
        }
        Test.stopTest();
    }

    // ─── TEST 7: Missing Lead ID → exception ─────────────────────────────────
    @isTest
    static void testMissingLeadIdThrowsException() {
        Test.startTest();
        try {
            LeadQualifierController.qualifyLead('Some bio text here.', '');
            System.assert(false, 'Should have thrown');
        } catch (LeadQualifierController.LeadQualifierException e) {
            System.assert(e.getMessage().contains('required'), 'Should say required');
        }
        Test.stopTest();
    }

    // ─── TEST 8: Invalid Lead ID → exception ──────────────────────────────────
    @isTest
    static void testInvalidLeadIdThrowsException() {
        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Hot', 80));
        Test.startTest();
        try {
            LeadQualifierController.qualifyLead('Some bio text.', '001000000000000AAA');
            System.assert(false, 'Should have thrown');
        } catch (LeadQualifierController.LeadQualifierException e) {
            System.assert(e.getMessage().contains('not found'), 'Should say not found');
        }
        Test.stopTest();
    }

    // ─── TEST 9: Lead Rating updated in CRM ──────────────────────────────────
    @isTest
    static void testLeadRatingUpdated() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Hot', 90));
        Test.startTest();
        LeadQualifierController.qualifyLead(
            'CEO with large budget wanting immediate enterprise SaaS demo.',
            lead.Id
        );
        Test.stopTest();

        Lead updated = [SELECT Rating, Description FROM Lead WHERE Id = :lead.Id];
        System.assertEquals('Hot', updated.Rating, 'Lead.Rating should be Hot');
        System.assert(updated.Description.contains('AI Qualification Score'),
                      'Description should contain AI score info');
    }

    // ─── TEST 10: Score history saved to Lead_Score__c ───────────────────────
    @isTest
    static void testScoreHistorySaved() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Hot', 80));
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'VP Engineering evaluating B2B SaaS tools.',
                lead.Id
            );
        Test.stopTest();

        System.assertNotEquals(null, r.scoreHistoryId, 'History ID should be returned');

        // Query directly — don't call controller method in test
        List<Lead_Score__c> history =
            [SELECT Score_Label__c, Fit_Score__c FROM Lead_Score__c WHERE Lead__c = :lead.Id];
        System.assertEquals(1,     history.size(),             'One history record should exist');
        System.assertEquals('Hot', history[0].Score_Label__c, 'Score label should be Hot');
    }

    // ─── TEST 11: Multiple history records (query via SOQL, not controller) ───
    @isTest
    static void testMultipleHistoryRecords() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Hot', 80));
        Test.startTest();
        LeadQualifierController.qualifyLead('First bio evaluation.', lead.Id);
        LeadQualifierController.qualifyLead('Second bio evaluation.', lead.Id);
        Test.stopTest();

        // Query via SOQL directly — avoids cacheable method restriction in tests
        List<Lead_Score__c> history =
            [SELECT Id FROM Lead_Score__c WHERE Lead__c = :lead.Id ORDER BY CreatedDate DESC];
        System.assertEquals(2, history.size(), 'Should have 2 history records');
    }

    // ─── TEST 12: No email domain → Grok still scores ────────────────────────
    @isTest
    static void testNoEmailDomainStillScores() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'No' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockGrokOnly('Warm', 50));
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'Manager at a tech company looking to buy software.',
                lead.Id
            );
        Test.stopTest();

        System.assertNotEquals(null, r.score, 'Should score even without email domain');
    }

    // ─── TEST 13: C-Suite detected in rule-based fallback ────────────────────
    @isTest
    static void testCSuiteRuleBasedFallback() {
        Lead lead = [SELECT Id FROM Lead WHERE FirstName = 'Sarah' LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new MockAllFail());
        Test.startTest();
        LeadQualifierController.QualificationResult r =
            LeadQualifierController.qualifyLead(
                'Founder and CEO of a Series B fintech startup. Evaluating enterprise tools with full budget approved.',
                lead.Id
            );
        Test.stopTest();

        System.assertEquals('C-Suite', r.seniority, 'CEO/Founder should map to C-Suite');
        System.assertEquals('Hot',     r.score,     'C-Suite with intent should be Hot');
    }
}