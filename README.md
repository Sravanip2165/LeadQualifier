<img width="1877" height="985" alt="image" src="https://github.com/user-attachments/assets/86096d84-cc7c-435b-b25b-d7b1a7f0476f" />

<img width="1874" height="1004" alt="Screenshot 2026-03-29 213541" src="https://github.com/user-attachments/assets/4bcaa146-a27b-49d3-ad65-66c52717d1ef" />

<img width="1897" height="986" alt="Screenshot 2026-03-29 213428" src="https://github.com/user-attachments/assets/2842a2b8-d25d-4819-bafe-75310f723572" />



# AI Lead Qualifier (Salesforce + Groq)

An AI-powered lead qualification system built on Salesforce using Apex and Lightning Web Components.
The application analyzes prospect bios (e.g., LinkedIn summaries) to generate lead scores, detect seniority, estimate budget, and recommend outreach strategies.

---

## Overview

This project enhances CRM workflows by automating lead evaluation. It combines external AI (Groq LLaMA3) with Salesforce data to produce actionable insights, store results, and trigger follow-up actions.

---

## Key Features

* AI-driven lead scoring using Groq (LLaMA3)
* Seniority detection (C-Suite, VP, Manager, Technical, IC)
* Budget estimation (High, Medium, Low, Unknown)
* Intent and signal extraction from text
* Fit score calculation (0–100)
* Lead classification (Hot, Warm, Cold)
* Automatic update of Salesforce Lead records
* Automatic creation of follow-up Tasks
* Score history tracking via custom object (`Lead_Score__c`)
* Fallback rule-based engine if API fails
* Mobile-friendly access via Salesforce or direct link

---

## Architecture

User Input (Bio)
→ Enrichment (Hunter.io)
→ AI Processing (Groq API)
→ Scoring Engine
→ Salesforce Updates (Lead + Task + History)

---

## Technology Stack

* Frontend: Lightning Web Components (LWC)
* Backend: Apex (Salesforce)
* AI Provider: Groq (LLaMA3 models)
* Enrichment: Hunter.io
* Data Storage: Salesforce Objects

---

## Setup Instructions

### 1. Clone Repository

```bash
git clone https://github.com/your-username/ai-lead-qualifier.git
```

---

### 2. Salesforce Configuration

* Deploy Apex classes and LWC components
* Create custom object: `Lead_Score__c`
* Add fields:

  * Score_Label__c (Text)
  * Fit_Score__c (Number)
  * Seniority__c (Text)
  * Budget__c (Text)
  * Signals__c (Long Text)
  * Source__c (Text)
  * Lead__c (Lookup → Lead)

---

### 3. Remote Site Settings

Add the following endpoints:

```
https://api.groq.com
https://api.hunter.io
```

---

### 4. API Keys

#### Groq API

* Generate key from: https://console.groq.com
* Update Apex:

```apex
req.setHeader('Authorization', 'Bearer gsk_YOUR_KEY');
```

#### Hunter.io API

```apex
api_key=YOUR_HUNTER_KEY
```

---

## How It Works

1. User inputs a prospect bio
2. System enriches company details using Hunter.io
3. Bio is sent to Groq AI for analysis
4. AI returns structured insights
5. System:

   * Calculates fit score
   * Classifies lead
   * Updates Lead record
   * Creates Task
   * Stores history

---

## Example

### Input

```
CTO at a fintech startup. Evaluating AI tools to automate operations. Managing a team of 50+ engineers with allocated budget for digital transformation.
```

### Output

* Score: Hot
* Fit Score: 90
* Seniority: VP-Level / C-Suite
* Budget: High
* Signals:

  * Active buying intent
  * Budget allocated
  * Leadership role

---

## Data Model

### Lead (Standard Object)

* Updated with AI score and summary

### Lead_Score__c (Custom Object)

* Stores historical scoring data
* Linked to Lead via lookup

### Task

* Created automatically for follow-up actions

---

## Mobile Access

The application can be accessed via:

```
https://your-org.lightning.force.com/lightning/n/Your_App_Name
```

This link can be added to a mobile home screen for app-like usage.

---

## Error Handling

* API failures fallback to rule-based scoring
* Debug logs available via Salesforce Developer Console
* Common errors:

  * 400: Invalid request body
  * 401: Invalid API key
  * 403: Permission or quota issue

---

## Limitations

* Free API tiers may have rate limits
* AI output parsing may require refinement
* Dependent on external API availability

---

## Future Enhancements

* Fully dynamic AI response parsing
* Improved UI/UX design
* Analytics dashboard
* Multi-language support
* CRM pipeline integration

---

## Author

Syam

---

## License

This project is for educational and demonstration purposes.
