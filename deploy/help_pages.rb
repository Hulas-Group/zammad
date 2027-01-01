# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Help pages for the knowledge base. Each page is added once and never changed after that, so edits
# made in Zammad stay. New pages are only visible to IT until somebody publishes them.

UserInfo.current_user_id = 1

english = Locale.find_by!(locale: 'en-us')
base    = KnowledgeBase.first || KnowledgeBase.create!(
  iconset: 'FontAwesome', color_highlight: '#b53c12', color_header: '#ffffff', color_header_link: '#1f2328',
  homepage_layout: 'grid', category_layout: 'grid', active: true, kb_locales_attributes: [{ system_locale_id: english.id, primary: true }]
)
language = base.kb_locales.find_by(primary: true)

category = lambda do |data, parent = nil|
  siblings = KnowledgeBase::Category.where(knowledge_base: base, parent: parent)
  siblings.joins(:translations).find_by(knowledge_base_category_translations: { title: data['title'] }) ||
    KnowledgeBase::Category.create!(knowledge_base: base, parent: parent, category_icon: data['icon'],
                                    category_sorting_mode: 'manual', answer_sorting_mode: 'manual',
                                    translations_attributes: [{ title: data['title'], kb_locale_id: language.id }])
end

html = lambda do |page|
  h     = ->(text) { ERB::Util.html_escape(text) }
  link  = ->(title, url) { "<a href=\"#{h.call(url)}\">#{h.call(title)}</a>" }
  parts = []
  if page['check']
    sources = page.fetch('sources', []).map { |url| link.call('source', url) }.join(', ')
    parts << "<blockquote><b>For IT: check this, then delete this box and publish.</b> #{h.call(page['check'])} #{sources}</blockquote>"
  end
  parts << "<p>#{h.call(page['intro'])}</p>" if page['intro']
  parts << "<ol>#{page['steps'].map { |step| "<li>#{h.call(step)}</li>" }.join}</ol>" if page['steps']
  parts << "<ul>#{page['links'].map { |title, url| "<li>#{link.call(title, url)}</li>" }.join}</ul>" if page['links']
  parts << "<p><b>Does it still not work?</b> #{h.call(page['help'])}</p>" if page['help']
  parts.join
end

# Written by customize.rb, which runs first.
done  = Setting.get('hulas_setup') || []
added = 0
add   = lambda do |place, pages|
  Array(pages).each do |page|
    key = "Help page: #{page['title']}"
    next if done.include?(key)

    done << key
    next if KnowledgeBase::Answer.joins(:translations).exists?(category: place, knowledge_base_answer_translations: { title: page['title'] })

    KnowledgeBase::Answer.create!(
      category: place, internal_at: Time.current, internal_by_id: 1,
      translations_attributes: [{ title: page['title'], kb_locale_id: language.id, content_attributes: { body: html.call(page) } }]
    )
    added += 1
  end
end

# The first nine drafts are part of the pages below. They go only if nobody has worked on them.
['SAP B1: sign in', 'SAP B1: documents', 'SAP B1: slow or not printing', 'Ask IT for help'].each do |title|
  old = KnowledgeBase::Category.where(knowledge_base: base, parent: nil).joins(:translations)
    .find_by(knowledge_base_category_translations: { title: title })
  next if !old || old.children.any?

  untouched = old.answers.all? do |answer|
    [answer.internal_at, answer.published_at, answer.archived_at].none? &&
      answer.translations.all? { |text| text.updated_at - text.created_at < 5 }
  end
  old.full_destroy! if untouched
end

sections = JSON.parse(<<~'JSON')
  [
   {
    "title": "SAP Business One",
    "icon": "f1c0",
    "categories": [
     {
      "title": "Getting started",
      "icon": "f11d",
      "pages": [
       {
        "title": "Sign in and choose the company",
        "steps": [
         "Open SAP Business One from your desktop or Start menu.",
         "In the login window, check the company name.",
         "If the company is wrong, choose Change Company and select the right one.",
         "Type your user name and password.",
         "Confirm the login, then check your user name and company at the top of the screen."
        ],
        "intro": "Pick the right company database before you start work.",
        "help": "Send IT a ticket with a screenshot of the whole window.",
        "check": "Write the correct company database names and say which one is for testing.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/getting-started-with-sap-business-one"
        ]
       },
       {
        "title": "Switch to another company or user",
        "steps": [
         "Finish or close any document you are editing.",
         "Click your user name and company at the top centre of the screen, or open Administration > Choose Company.",
         "In the Choose Company window, select the company.",
         "Enter the user name and password for that company.",
         "Check the company name at the top before you enter anything."
        ],
        "intro": "You can change company without closing the program.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/getting-started-with-sap-business-one"
        ]
       },
       {
        "title": "Find an existing document or record",
        "steps": [
         "Open the window you need, for example Sales - A/R > Sales Order.",
         "Press Ctrl+F, or choose Data > Find.",
         "Type the document number, or part of a name between asterisks (for example *steel*).",
         "Press Enter.",
         "If a list appears, double-click the correct line."
        ],
        "intro": "Find mode searches for records that were already saved.",
        "help": "If nothing is found, check the company and the number, then ask the person who created it.",
        "check": "Test the asterisk search on document windows; the SAP example uses business partners.",
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/d2/b306b888e04638a01c413187501933/content.htm"
        ]
       },
       {
        "title": "Show or hide columns with Form Settings",
        "steps": [
         "Open the window you want to change.",
         "Choose Tools > Form Settings, or click the Form Settings icon in the toolbar.",
         "Open the Table Format tab.",
         "Tick the columns you want to see and clear the ones you do not want.",
         "Click OK to save."
        ],
        "intro": "Use this when a column you need is missing from a table.",
        "help": "If the column is not in the list, ask IT.",
        "check": "Confirm the tab name Table Format on your version. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo91/helpdata/en/45/10026ccf465d7ae10000000a11466f/content.htm",
         "https://help.sap.com/saphelp_sbo92/helpdata/en/45/22e93573c80108e10000000a114a6b/content.htm"
        ]
       },
       {
        "title": "Take a screenshot of a SAP B1 error",
        "steps": [
         "Do not close the error message.",
         "If the message has gone, open the System Messages Log in SAP B1.",
         "Press Windows key + Shift + S.",
         "Drag over the SAP B1 window, including the bottom message bar.",
         "Paste the picture into your ticket or email with Ctrl+V.",
         "Add what you were doing and the document number."
        ],
        "intro": "A screenshot helps IT fix the problem faster.",
        "check": "Add how to raise an IT ticket here.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/getting-started-with-sap-business-one",
         "https://support.microsoft.com/en-us/windows/apps/use-snipping-tool-to-capture-screenshots"
        ]
       },
       {
        "title": "Useful keyboard shortcuts",
        "steps": [
         "Press Ctrl+F for Find mode and Ctrl+A for Add mode.",
         "Press Ctrl+D to duplicate the open document or record.",
         "Press Ctrl+Left Arrow or Ctrl+Right Arrow to move between records.",
         "Press Tab in a code field to open or confirm the list of choices.",
         "In a date field, type * and press Tab to enter today.",
         "Press Ctrl+P to print, and F1 for help on the current window."
        ],
        "intro": "These save time in daily work.",
        "check": "Shortcut sheet is from 2015; test these on your version.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/getting-started-with-sap-business-one"
        ]
       },
       {
        "title": "SAP B1 asks for a new password, or you forgot it",
        "steps": [
         "If SAP B1 asks you to change your password at sign in, enter a new one and confirm it.",
         "Choose a password you do not use anywhere else.",
         "Check that Caps Lock is off when you type it.",
         "If you forgot it, stop trying so the account does not lock.",
         "Send IT a ticket with your SAP B1 user name and company."
        ],
        "intro": "Only an IT superuser can reset or unlock a SAP B1 account.",
        "help": "Never send your password to IT.",
        "check": "State the local password rules and where users can change their own password (path not confirmed). Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo91/helpdata/en/45/06b8a57d720487e10000000a155369/content.htm"
        ]
       },
       {
        "title": "Free SAP Business One courses",
        "intro": "SAP has free online lessons. They are in English.",
        "links": [
         [
          "Getting started",
          "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/getting-started-with-sap-business-one"
         ],
         [
          "Journal entries",
          "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/posting-manual-journal-entry-1"
         ],
         [
          "Chart of accounts",
          "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/exploring-the-chart-of-accounts-1"
         ],
         [
          "Payments",
          "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/handling-payments-1"
         ],
         [
          "Bank reconciliation",
          "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/exploring-the-bank-account-reconciliation-options-1"
         ],
         [
          "Sales, step by step",
          "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-sales-process-in-sap-business-one"
         ],
         [
          "Solving problems in sales",
          "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/solving-issues-in-sales"
         ],
         [
          "Purchasing, step by step",
          "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-procurement-process-in-sap-business-one"
         ],
         [
          "Bill of materials",
          "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/utilizing-bill-of-materials-bom-in-sap-business-one"
         ],
         [
          "Production, step by step",
          "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-production-process-in-sap-business-one"
         ]
        ]
       }
      ]
     },
     {
      "title": "Errors and system issues",
      "icon": "f071",
      "pages": [
       {
        "title": "Your SAP B1 user is locked",
        "steps": [
         "Stop trying to sign in.",
         "Note your SAP B1 user name and the company.",
         "Take a screenshot of the message.",
         "Send IT a ticket asking for an unlock.",
         "Sign in after IT confirms, and set a new password if asked."
        ],
        "intro": "Too many wrong passwords lock the account.",
        "help": "Only an IT superuser can unlock. Never share your password.",
        "sources": [
         "https://help.sap.com/saphelp_sbo91/helpdata/en/45/06b8a57d720487e10000000a155369/content.htm"
        ]
       },
       {
        "title": "No licence, or cannot open a window with your current licence",
        "steps": [
         "Write down the exact message.",
         "Note which window you tried to open.",
         "Do not sign in with a colleague's account.",
         "Send IT the message, window name and your user name.",
         "After IT assigns the licence, sign out and sign in again."
        ],
        "intro": "Your user has no licence for that part of SAP B1.",
        "check": "The read source covers the window message; confirm the text shown for no free licence at login.",
        "sources": [
         "https://help.sap.com/saphelp_sbo900/helpdata/EN/84/f7beb0b3a0420eae246e1a67f69404/content.htm"
        ]
       },
       {
        "title": "No matching records found (ODBC -2028)",
        "steps": [
         "Check you are in the correct company.",
         "Check the document number, item, account or partner you typed.",
         "Close the window, open it again and retry once.",
         "If it happens when adding a document, note each item and account on it.",
         "Send IT a screenshot and the document number."
        ],
        "intro": "SAP B1 could not find a record it needed.",
        "check": "Causes vary; SAP notes were read only as previews. Missing rights can also cause it. Try the steps on a real computer first.",
        "sources": [
         "https://userapps.support.sap.com/sap/support/knowledge/en/3713823",
         "https://userapps.support.sap.com/sap/support/knowledge/en/2884690"
        ]
       },
       {
        "title": "Another user or operation modified data (ODBC -2039)",
        "steps": [
         "Copy down the changes you typed.",
         "Close the window without forcing an update.",
         "Open the document again.",
         "Check what is now saved.",
         "Enter your change again and click Update."
        ],
        "intro": "Someone or something changed the record while you had it open.",
        "help": "If it repeats with nobody else editing, send IT a ticket.",
        "check": "SAP note read only as preview. Try the steps on a real computer first.",
        "sources": [
         "https://userapps.support.sap.com/sap/support/knowledge/en/3195415"
        ]
       },
       {
        "title": "Date deviates from permissible range",
        "steps": [
         "Check the Posting Date.",
         "Check the Due Date or Delivery Date.",
         "Check the Document Date.",
         "Correct any typing mistake, especially the year.",
         "If the dates are right, ask Accounts to check the posting period."
        ],
        "intro": "A date on the document is outside the dates allowed for the posting period.",
        "help": "Only accounts staff should change posting periods.",
        "check": "Name who manages posting periods."
       },
       {
        "title": "Posting period is locked",
        "steps": [
         "Check you typed the correct posting date.",
         "Do not change the date only to get past the message if it would be wrong.",
         "Note the document type, date and amount.",
         "Ask Accounts whether the period can be opened or which date to use."
        ],
        "intro": "Accounts locked that period so no new entries go in.",
        "check": "Add exact message text and the month-end closing dates. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/working-with-the-posting-periods-process-1"
        ]
       },
       {
        "title": "Quantity falls into negative inventory",
        "steps": [
         "Do not ask to switch off the stock block.",
         "Check the warehouse on the document line.",
         "Open Inventory > Inventory Reports > Inventory in Warehouse Report for that item.",
         "If goods arrived but are not entered, ask for the Goods Receipt PO or transfer first.",
         "Correct the quantity or warehouse, then add again."
        ],
        "intro": "The warehouse does not have enough stock for this document.",
        "help": "Ask the store keeper to check physical stock.",
        "check": "Confirm menu paths and button names on your version. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo900/helpdata/EN/45/22e92873c80108e10000000a114a6b/content.htm",
         "https://help.sap.com/saphelp_sbo900/helpdata/EN/4c/1ef8d283ba40e9a26ba19eaf3cec02/content.htm"
        ]
       },
       {
        "title": "Exchange rate is missing",
        "steps": [
         "Note the currency and the date in the message.",
         "Check the date on your document.",
         "Ask the person who enters rates to add the rate for that date.",
         "Return to your document and add it again."
        ],
        "intro": "A foreign currency has no rate for the document date.",
        "check": "Add the exact message text and who enters rates. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo901/helpdata/en/49/b6deaa13e54d5d9639f28fa06f938f/content.htm",
         "https://userapps.support.sap.com/sap/support/knowledge/en/2693418"
        ]
       },
       {
        "title": "SAP B1 is slow or frozen",
        "steps": [
         "Wait a minute if a large report is running; use a shorter date range next time.",
         "Check whether other programs and websites are also slow.",
         "Ask a colleague whether SAP B1 is slow for them too.",
         "Save what you can, close SAP B1 and open it again.",
         "Restart your computer.",
         "Send IT the time, the window and what you clicked."
        ],
        "help": "If many users are affected, call IT at once.",
        "check": "General advice; SAP note read only as a title. Say when force-closing is acceptable. Try the steps on a real computer first.",
        "sources": [
         "https://userapps.support.sap.com/sap/support/knowledge/en/3107985"
        ]
       },
       {
        "title": "Cannot connect to the server, licence server or SLD",
        "steps": [
         "Check your network cable or Wi-Fi.",
         "If you work from outside the office, connect the VPN first.",
         "Open another company website or shared folder to test the network.",
         "Restart your computer and try once more.",
         "Ask a colleague whether they can sign in.",
         "Send IT the exact message and a screenshot."
        ],
        "intro": "SAP B1 cannot reach the company server.",
        "help": "If many users cannot sign in, call IT; do not restart any server.",
        "check": "Add local connection details and whether VPN is needed. Try the steps on a real computer first.",
        "sources": [
         "https://userapps.support.sap.com/sap/support/knowledge/en/3495200",
         "https://support.sana-commerce.com/Content/Knowledge-Base/SAPB1-Knowledge-Base/Failed-Connect-Logon-SLD.htm"
        ]
       }
      ]
     },
     {
      "title": "Accounts (Financials)",
      "icon": "f1ec",
      "pages": [
       {
        "title": "Post a manual journal entry",
        "steps": [
         "Open Financials > Journal Entry.",
         "Enter the posting date, due date, document date and remarks.",
         "In G/L Acct/BP Code, press Tab to choose an account, or Ctrl+Tab to choose a business partner.",
         "Enter the debit or credit amount on each line.",
         "Check that total debit equals total credit.",
         "Click Add."
        ],
        "intro": "Check the accounts and dates before you add, because posted entries cannot be deleted.",
        "check": "Confirm who may post manual entries and whether journal vouchers or approval are required. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/posting-manual-journal-entry-1"
        ]
       },
       {
        "title": "Reverse or cancel a wrong manual journal entry",
        "steps": [
         "Open Financials > Journal Entry and find the entry.",
         "Check the number, date and amounts.",
         "Choose Data > Cancel.",
         "Check the reversal details that appear, then add the reversal.",
         "Post a new journal entry with the correct values."
        ],
        "intro": "Reverse the wrong entry first, then post the correct one.",
        "help": "Ask the accounts head before reversing an older period.",
        "check": "Confirm accounts staff may reverse entries. Entries created by invoices or payments must be cancelled from the source document. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/posting-manual-journal-entry-1"
        ]
       },
       {
        "title": "Run a trial balance",
        "steps": [
         "Open Financials > Financial Reports > Financial > Trial Balance.",
         "Tick G/L Accounts, and Business Partners if you need them.",
         "Set the posting date range.",
         "Choose the report type, such as Annual, Quarterly or Monthly.",
         "Tick options such as Hide Zero Balanced Acct if needed.",
         "Confirm the selection to open the report."
        ],
        "intro": "This shows balances of accounts for a date range.",
        "check": "Confirm the fiscal year dates used locally. The source does not name the button that runs the report.",
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/45/1a32dcb3ca29efe10000000a114a6b/content.htm"
        ]
       },
       {
        "title": "See the entries behind an account balance",
        "steps": [
         "Open Financials > Chart of Accounts.",
         "Choose the drawer, then click the account (posting accounts are shown in black).",
         "Click the orange link arrow next to the Balance field.",
         "Set the posting date range if needed.",
         "Click the link arrow on a line to open the entry."
        ],
        "intro": "Drill down from the chart of accounts.",
        "check": "Confirm users have rights to view account balances. New accounts should be created only by accounts staff. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/exploring-the-chart-of-accounts-1",
         "https://help.sap.com/saphelp_sbo900/helpdata/en/99/af8542731a45e9b124d83a04d6144d/content.htm"
        ]
       },
       {
        "title": "Enter a daily exchange rate",
        "steps": [
         "Open Administration > Exchange Rates and Indexes.",
         "Select the Exchange Rates tab.",
         "Choose the month and year.",
         "Type the rate where the date row meets the currency column.",
         "Click Update."
        ],
        "intro": "Foreign currency documents need a rate for their date.",
        "check": "Name who enters rates each day, the rate source, and whether the company uses direct or indirect rates. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo901/helpdata/en/49/b6deaa13e54d5d9639f28fa06f938f/content.htm"
        ]
       }
      ]
     },
     {
      "title": "Banking and payments",
      "icon": "f19c",
      "pages": [
       {
        "title": "Record a customer payment (incoming)",
        "steps": [
         "Open Banking > Incoming Payments > Incoming Payments.",
         "Choose the customer in the Code field.",
         "In the Selected column, tick the invoices being paid.",
         "Change the amount if the customer paid only part, or use Payment on Account if there is no invoice.",
         "Open Payment Means, choose Cash, Check, Bank Transfer or Credit Card, and enter the details.",
         "Click Add."
        ],
        "intro": "Apply the money to the correct invoices.",
        "check": "Confirm the menu path, the cash and bank accounts to use, and cheque handling. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/handling-payments-1"
        ]
       },
       {
        "title": "Record a vendor payment (outgoing)",
        "steps": [
         "Open Banking > Outgoing Payments > Outgoing Payments.",
         "Choose the vendor in the Code field.",
         "Tick the invoices you are paying.",
         "Open Payment Means and choose the method.",
         "Check the bank account, amount and date.",
         "Click Add."
        ],
        "intro": "Check the vendor and bank details before adding.",
        "check": "Confirm the menu path, approval rules and TDS handling. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/handling-payments-1"
        ]
       },
       {
        "title": "Reconcile a bank account with the statement",
        "steps": [
         "Open Banking > Bank Statements and External Reconciliations > Reconciliation.",
         "Select the bank account.",
         "Enter the statement lines in the Process External Bank Statement window, or check the imported ones.",
         "Match each statement line with the SAP B1 transaction.",
         "Add any missing entries such as bank charges.",
         "Reconcile only when the difference is zero."
        ],
        "intro": "Match SAP B1 bank entries to the bank statement.",
        "check": "Confirm which method the company uses (Reconciliation, Manual Reconciliation or Bank Statement Processing). Use only one. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/exploring-the-bank-account-reconciliation-options-1"
        ]
       },
       {
        "title": "A paid invoice still shows as open",
        "steps": [
         "Open the Business Partners module and choose Internal Reconciliations > Reconciliation.",
         "Keep the reconciliation type Manual.",
         "Select the business partner, then click Reconcile.",
         "Tick the payment and the invoice it pays.",
         "Check the amounts, then complete the reconciliation."
        ],
        "intro": "This happens when a payment was posted on account.",
        "help": "Ask accounts before reconciling if you are not sure which invoice was paid.",
        "check": "Confirm the final button name and that users may reconcile. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/handling-accounting-in-sap-business-one/managing-internal-reconciliation-1"
        ]
       }
      ]
     },
     {
      "title": "Business Partners",
      "icon": "f0c0",
      "pages": [
       {
        "title": "Add a new customer, vendor or lead",
        "steps": [
         "Open Business Partners > Business Partner Master Data.",
         "Press Ctrl+F and search the name with asterisks to make sure it does not exist.",
         "Press Ctrl+A for Add mode.",
         "Beside the Code field, choose Customer, Vendor or Lead.",
         "Enter the code (or choose the numbering series), name, group and currency.",
         "Fill in phone, address, tax number and payment terms, then click Add."
        ],
        "intro": "Search first so you do not create the same party twice.",
        "check": "State the code format, mandatory fields such as PAN/VAT number, and who may create partners. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/docs/SAP_BUSINESS_ONE/68a2e87fb29941b5bf959a184d9c6727/44f3e8acc4b80486e10000000a155369.html",
         "https://help.sap.com/saphelp_sbo92/helpdata/en/d2/b306b888e04638a01c413187501933/content.htm"
        ]
       },
       {
        "title": "Find a customer or vendor",
        "steps": [
         "Open Business Partners > Business Partner Master Data.",
         "Press Ctrl+F.",
         "Type part of the name between asterisks, or the start of the code followed by *.",
         "Press Enter.",
         "Double-click the correct record in the list."
        ],
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/d2/b306b888e04638a01c413187501933/content.htm"
        ]
       },
       {
        "title": "Code already exists when adding a business partner",
        "steps": [
         "Do not keep trying with the same code.",
         "Press Ctrl+F and search for that code and name.",
         "If the record exists, use it instead of making a new one.",
         "If not, check whether the numbering series or code you chose is correct.",
         "A code also cannot match a G/L account code."
        ],
        "intro": "Every business partner code must be unique.",
        "help": "Send IT a ticket with a screenshot of the whole window.",
        "check": "Add the local code rule and exact message text. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/docs/SAP_BUSINESS_ONE/68a2e87fb29941b5bf959a184d9c6727/44f3e8acc4b80486e10000000a155369.html",
         "https://userapps.support.sap.com/sap/support/knowledge/en/3528029"
        ]
       },
       {
        "title": "Add a contact person",
        "steps": [
         "Open the business partner record.",
         "Open the Contact Persons tab.",
         "Add a new contact and enter name, phone and email.",
         "To make this the main contact, click Set as Default.",
         "Click Update."
        ],
        "check": "Confirm how a new contact row is started on your version. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/docs/SAP_BUSINESS_ONE/68a2e87fb29941b5bf959a184d9c6727/44f3e8a6c4b80486e10000000a155369.html"
        ]
       },
       {
        "title": "Check or change a customer credit limit",
        "steps": [
         "Open the customer in Business Partner Master Data.",
         "Open the Payment Terms tab.",
         "Check the Credit Limit and Commitment Limit fields.",
         "If approved, enter the new values (commitment limit must not be below credit limit).",
         "Click Update."
        ],
        "intro": "Change limits only with written approval.",
        "check": "Name who approves credit limits and whether SAP B1 blocks or only warns. Try the steps on a real computer first.",
        "sources": [
         "https://support.sana-commerce.com/content/ERP-User-Guide/SAPB1/Customers/Credit-Limit-SAPB1.htm"
        ]
       }
      ]
     },
     {
      "title": "Sales",
      "icon": "f07a",
      "pages": [
       {
        "title": "Create a sales quotation",
        "steps": [
         "Open Sales - A/R > Sales Quotation.",
         "Choose the customer.",
         "Set the dates, including Valid Until.",
         "Add item numbers, quantities, prices and tax codes.",
         "Check the total, then click Add."
        ],
        "check": "Confirm menu path, tax codes and approval rules. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-sales-process-in-sap-business-one"
        ]
       },
       {
        "title": "Make a sales order from a quotation",
        "steps": [
         "Find the quotation in Sales - A/R > Sales Quotation.",
         "Click Copy To and choose Sales Order.",
         "Check quantities, prices and warehouse.",
         "Enter the delivery date.",
         "Click Add."
        ],
        "intro": "The order reserves stock for the customer.",
        "check": "Confirm menu path. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-sales-process-in-sap-business-one"
        ]
       },
       {
        "title": "Deliver goods from a sales order",
        "steps": [
         "Open the order in Sales - A/R > Sales Order.",
         "Click Copy To and choose Delivery.",
         "Change quantities if you send only part.",
         "Check the warehouse and any batch or serial numbers.",
         "Click Add."
        ],
        "intro": "A delivery reduces stock, so add it only when goods leave.",
        "check": "Confirm menu path and gate pass process. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-sales-process-in-sap-business-one"
        ]
       },
       {
        "title": "Make an A/R invoice from a delivery",
        "steps": [
         "Open the delivery in Sales - A/R > Delivery.",
         "Click Copy To and choose A/R Invoice.",
         "Check the customer, tax, dates and total.",
         "Click Add.",
         "Print the invoice."
        ],
        "check": "Confirm menu path and any tax-authority billing rules for invoices and reprints. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-sales-process-in-sap-business-one"
        ]
       },
       {
        "title": "Give a credit memo to a customer",
        "steps": [
         "Open the original A/R invoice.",
         "Click Copy To and choose A/R Credit Memo.",
         "Keep only the lines and quantities being credited.",
         "If no goods come back, tick Without Qty Posting on item lines.",
         "Write the reason in Remarks, then click Add."
        ],
        "intro": "Use it to reverse all or part of an invoice.",
        "help": "If Copy To is not available because the invoice is closed, ask Accounts.",
        "check": "Confirm approval and tax rules. For a fully paid (closed) invoice, accounts should handle it. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/solving-issues-in-sales"
        ]
       },
       {
        "title": "Cancel a wrong delivery or invoice",
        "steps": [
         "Open the wrong document and check its number.",
         "Choose Data > Cancel.",
         "Read the message, then add the cancellation document.",
         "Check the original now shows as cancelled.",
         "If the goods were delivered and already invoiced, use a credit memo instead of a return."
        ],
        "intro": "SAP B1 never deletes a posted document; it creates a reversing one.",
        "help": "If SAP B1 refuses, send IT the document number and the exact message.",
        "check": "Confirm who may cancel and the allowed number of days. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/solving-issues-in-sales"
        ]
       }
      ]
     },
     {
      "title": "Purchasing",
      "icon": "f0d1",
      "pages": [
       {
        "title": "Raise a purchase request",
        "steps": [
         "Open Purchasing - A/P > Purchase Request.",
         "Check the Requester is you.",
         "Set the Required Date.",
         "On the Contents tab, add items or services, quantity and required date on each line.",
         "Explain the need in Remarks.",
         "Click Add."
        ],
        "intro": "Ask the purchasing team for goods or services.",
        "check": "Confirm approval flow.",
        "sources": [
         "https://help.sap.com/saphelp_sbo900/helpdata/en/14/a253c317644071ba0b32679a147874/content.htm"
        ]
       },
       {
        "title": "Create a purchase order",
        "steps": [
         "Open Purchasing - A/P > Purchase Order.",
         "Choose the vendor.",
         "Enter the delivery date.",
         "Add items, quantities, prices and tax codes, or use Copy From for an approved request.",
         "Check the total, then click Add."
        ],
        "intro": "The purchase order tells the vendor what you agree to buy.",
        "check": "Confirm menu path and approval limits. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-procurement-process-in-sap-business-one"
        ]
       },
       {
        "title": "Receive goods (Goods Receipt PO)",
        "steps": [
         "Open Purchasing - A/P > Goods Receipt PO.",
         "Choose the vendor.",
         "Click Copy From and choose Purchase Orders.",
         "Select the order and change quantities to match the delivery.",
         "Check warehouse, then click Add."
        ],
        "intro": "Enter what actually arrived, not what was ordered.",
        "check": "Confirm menu path and quality check steps. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-procurement-process-in-sap-business-one"
        ]
       },
       {
        "title": "Enter the vendor invoice (A/P Invoice)",
        "steps": [
         "Open Purchasing - A/P > A/P Invoice.",
         "Choose the vendor.",
         "Click Copy From and choose Goods Receipt POs.",
         "Enter the vendor invoice number and invoice date.",
         "Compare amounts and tax with the paper invoice.",
         "Click Add."
        ],
        "intro": "Link it to the goods receipt so stock is not counted twice.",
        "check": "Confirm menu path, field names for vendor invoice number, and TDS handling. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-procurement-process-in-sap-business-one"
        ]
       }
      ]
     },
     {
      "title": "Inventory",
      "icon": "f1b3",
      "pages": [
       {
        "title": "Create a new item",
        "steps": [
         "Open Inventory > Item Master Data.",
         "Press Ctrl+F and search the description with asterisks.",
         "If it does not exist, press Ctrl+A.",
         "Enter the item code, description and item group.",
         "Tick Inventory Item, Sales Item and Purchase Item as they apply.",
         "Click Add."
        ],
        "intro": "Search first to avoid duplicate items.",
        "check": "State the item coding rule, UoM group (cannot change after first transaction) and who may create items. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo91/helpdata/en/45/221d4673c80108e10000000a114a6b/content.htm",
         "https://help.sap.com/saphelp_sbo92/helpdata/en/d2/b306b888e04638a01c413187501933/content.htm"
        ]
       },
       {
        "title": "Check stock by warehouse",
        "steps": [
         "Open Inventory > Inventory Reports > Inventory in Warehouse Report.",
         "Set the item range if the selection window offers it.",
         "Select the warehouses.",
         "Tick Hide Items with No Quantity in Stock if useful.",
         "Click OK."
        ],
        "check": "Confirm the item selection fields and the button that runs the report. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo900/helpdata/EN/45/22e92873c80108e10000000a114a6b/content.htm"
        ]
       },
       {
        "title": "Record a goods receipt not linked to a purchase",
        "steps": [
         "Open Inventory > Inventory Transactions > Goods Receipt.",
         "Enter the posting date.",
         "Add item, quantity, warehouse and account if asked.",
         "Write the reason in Remarks.",
         "Click Add."
        ],
        "intro": "Use this only for stock that did not come from a purchase order or production.",
        "check": "Confirm the menu path and who approves stock adjustments. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/45/22e93573c80108e10000000a114a6b/content.htm",
         "https://learning.sap.com/courses/discovering-sap-business-one-web-client-logistics/handling-goods-receipts-and-goods-issue"
        ]
       },
       {
        "title": "Issue goods from stock",
        "steps": [
         "Open Inventory > Inventory Transactions > Goods Issue.",
         "Enter the posting date.",
         "Add item, quantity and warehouse.",
         "Write who received the goods and why.",
         "Click Add."
        ],
        "intro": "Use this for stock going out without a sale.",
        "check": "Confirm who may issue goods and which account applies.",
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/45/22e93573c80108e10000000a114a6b/content.htm"
        ]
       },
       {
        "title": "Transfer stock between warehouses",
        "steps": [
         "Open Inventory > Inventory Transactions > Inventory Transfer.",
         "Choose the From Warehouse and To Warehouse.",
         "Add the items and quantities.",
         "Check batch, serial or bin choices if asked.",
         "Write the reason, then click Add."
        ],
        "check": "Confirm menu path and whether a transfer request is required first. Try the steps on a real computer first.",
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/45/22e93573c80108e10000000a114a6b/content.htm",
         "https://learning.sap.com/courses/discovering-sap-business-one-web-client-logistics/issuing-inventory-transfers-and-inventory-transfer-requests_e827be8b-5e5c-44af-bd17-afedcfa11990"
        ]
       }
      ]
     },
     {
      "title": "Production",
      "icon": "f013",
      "pages": [
       {
        "title": "Create a production bill of materials",
        "steps": [
         "Open Production > Bill of Materials.",
         "Choose the finished item.",
         "Set the BOM type to Production.",
         "Add each component or resource with quantity, warehouse and issue method.",
         "Click Add."
        ],
        "intro": "A bill of materials lists what is needed to make one product.",
        "check": "Confirm menu path and who may create or change BOMs. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/utilizing-bill-of-materials-bom-in-sap-business-one",
         "https://www.docsie.io/assets/tutorials/sap-business-one/create-a-bill-of-materials-bom/guide.pdf"
        ]
       },
       {
        "title": "Create and release a production order",
        "steps": [
         "Open Production > Production Order.",
         "Choose the item in Product No.",
         "Enter the Planned Quantity and dates.",
         "Check the component rows and click Add.",
         "Change the status to Released and click Update."
        ],
        "intro": "Components can be issued only after release.",
        "check": "Confirm menu path and who may release orders. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-production-process-in-sap-business-one"
        ]
       },
       {
        "title": "Issue materials to production",
        "steps": [
         "Open Production > Issue for Production.",
         "Click Production Order and select your released order.",
         "Choose the component rows.",
         "Check quantity and warehouse.",
         "Select batch or serial numbers if asked.",
         "Click Add."
        ],
        "intro": "Only components with the Manual issue method are issued this way.",
        "check": "Confirm which items are Manual and which are Backflush.",
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/44/f292eedf7365fbe10000000a1553f7/content.htm",
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-production-process-in-sap-business-one"
        ]
       },
       {
        "title": "Receive finished goods from production",
        "steps": [
         "Open the released order in Production Order.",
         "Right-click and choose Report Completion.",
         "Enter the completed quantity.",
         "Check the warehouse and any batch or serial numbers.",
         "Click Add."
        ],
        "intro": "This adds the finished product to stock.",
        "check": "Confirm the fields shown after Report Completion, and when supervisors close orders. Try the steps on a real computer first.",
        "sources": [
         "https://learning.sap.com/courses/managing-logistics-in-sap-business-one/running-the-production-process-in-sap-business-one"
        ]
       }
      ]
     },
     {
      "title": "Reports and printing",
      "icon": "f080",
      "pages": [
       {
        "title": "Preview and print a document",
        "steps": [
         "Open the document or report.",
         "Choose File > Preview, or click the Preview icon.",
         "Check the pages.",
         "Click the Print icon or press Ctrl+P.",
         "Choose the printer and print."
        ],
        "sources": [
         "https://help.sap.com/saphelp_sbo92/helpdata/en/45/1002adcf465d7ae10000000a11466f/content.htm",
         "https://help.sap.com/saphelp_sbo91/helpdata/en/45/10026ccf465d7ae10000000a11466f/content.htm"
        ]
       },
       {
        "title": "Export a report to Excel or PDF",
        "steps": [
         "Run the report and wait until it is complete.",
         "Click the MS-EXCEL icon for a spreadsheet, or the PDF icon for a PDF.",
         "Choose a folder and file name.",
         "Save, then open the file and check the data."
        ],
        "intro": "Keep exported files safe because they hold company data.",
        "check": "Confirm users have export rights.",
        "sources": [
         "https://help.sap.com/saphelp_sbo91/helpdata/en/45/10026ccf465d7ae10000000a11466f/content.htm"
        ]
       },
       {
        "title": "SAP does not print",
        "steps": [
         "Print a page from another program, for example Word. If that fails too, the printer is the problem and not SAP.",
         "In SAP, open the print preview.",
         "If the preview looks right, check which printer is chosen."
        ],
        "help": "Send us a ticket with the name of the printer and the document number."
       }
      ]
     }
    ]
   },
   {
    "title": "Ask IT for help",
    "icon": "f059",
    "pages": [
     {
      "title": "What to write in a ticket",
      "steps": [
       "Say what you were doing, for example \"adding a sales order\".",
       "Add a screenshot of the whole window. On Windows press Windows + Shift + S, then paste it into the email with Ctrl + V.",
       "Add the document number and the company.",
       "Say whether you can still work."
      ]
     }
    ]
   },
   {
    "title": "Windows and computer",
    "icon": "f108",
    "pages": [
     {
      "title": "Computer is slow",
      "steps": [
       "Save your work and close programs and browser tabs you do not need.",
       "Choose Start > Power > Restart.",
       "Open Start > Settings > Windows Update and click Check for updates.",
       "Open Start > Settings > System > Storage and check free space.",
       "Press Ctrl+Shift+Esc and look for a program using a lot of processor or memory."
      ],
      "help": "Send IT the computer name and when it is slow.",
      "check": "Steps are for Windows 11; check Windows 10 machines.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/tips-to-improve-pc-performance-in-windows-b3b3ef5b-5953-fb6a-2528-4bbed82fba96"
      ]
     },
     {
      "title": "Computer will not turn on",
      "steps": [
       "Check the power cable and the wall socket.",
       "For a laptop, connect the charger and wait 15 minutes.",
       "Check the monitor is switched on and its cable is firm.",
       "Remove USB devices, then press the power button once.",
       "If it still fails, call IT. Do not open the computer."
      ],
      "check": "No source was read for this page; it is general advice. Add the IT phone number and UPS guidance. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows"
      ]
     },
     {
      "title": "Install updates and restart",
      "steps": [
       "Save your work.",
       "Open Start > Settings > Windows Update.",
       "Click Check for updates.",
       "Let downloads finish and keep the computer plugged in.",
       "Click Restart now when asked."
      ],
      "check": "Confirm whether IT manages updates centrally.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/tips-to-improve-pc-performance-in-windows-b3b3ef5b-5953-fb6a-2528-4bbed82fba96",
       "https://support.microsoft.com/en-us/windows/deployment/updates-lifecycle/windows-update-faq"
      ]
     },
     {
      "title": "Stop updates restarting during work",
      "steps": [
       "Open Start > Settings > Windows Update.",
       "Choose Advanced options.",
       "Choose Active hours.",
       "Set your working hours."
      ],
      "check": "Company policy may lock this setting. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/deployment/updates-lifecycle/keep-your-pc-up-to-date-with-active-hours"
      ]
     },
     {
      "title": "Change your Windows password",
      "steps": [
       "Open Start > Settings > Accounts > Sign-in options.",
       "Choose Password, then Change.",
       "Enter your current password.",
       "Enter the new password twice and finish."
      ],
      "check": "If computers are on a company domain, users may need Ctrl+Alt+Del and the office network. Confirm. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-gb/windows/change-or-reset-your-password-in-windows-8271d17c-9f9e-443f-835a-8318c8f68b9c"
      ]
     },
     {
      "title": "Lock your screen when you leave",
      "steps": [
       "Press Windows key + L before you leave your desk.",
       "Check the lock screen appears.",
       "To return, enter your password or PIN."
      ],
      "check": "Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec"
      ]
     },
     {
      "title": "Disk is almost full",
      "steps": [
       "Open Start > Settings > System > Storage.",
       "Choose Temporary files and remove what you do not need.",
       "Check the Downloads folder and delete old files you are sure about.",
       "Move work files to the approved company folder.",
       "Empty the Recycle Bin only after checking it."
      ],
      "help": "Ask IT if space is still low.",
      "check": "Name the approved storage location.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/tips-to-improve-pc-performance-in-windows-b3b3ef5b-5953-fb6a-2528-4bbed82fba96"
      ]
     },
     {
      "title": "I deleted a file by mistake",
      "steps": [
       "Open the Recycle Bin.",
       "Right-click the file and choose Restore.",
       "If it was in OneDrive or SharePoint, open its web recycle bin and restore it there.",
       "Stop saving new files to that drive if you cannot find it.",
       "Send IT the file name, folder and time deleted."
      ],
      "check": "Say where backups exist and for how long. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/onedrive/restore-deleted-files-or-folders-in-onedrive",
       "https://support.microsoft.com/en-us/windows/experience/backup-recovery/windows-file-recovery"
      ]
     },
     {
      "title": "Take a screenshot",
      "steps": [
       "Show the screen you want to capture.",
       "Press Windows key + Shift + S.",
       "Drag over the area.",
       "Paste with Ctrl+V into your email or ticket.",
       "Hide private information before sending."
      ],
      "check": "Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/apps/use-snipping-tool-to-capture-screenshots"
      ]
     },
     {
      "title": "Second screen or projector shows nothing",
      "steps": [
       "Check power and that both ends of the cable are firm.",
       "Choose the correct input on the screen or projector.",
       "Press Windows key + P and choose Extend or Duplicate.",
       "Open Start > Settings > System > Display > Multiple displays and click Detect.",
       "Try another cable or port."
      ],
      "check": "Steps are for Windows 11; check Windows 10 machines. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/set-up-dual-monitors-on-windows-3d5c15dc-cc63-d850-aeb6-b41778147554"
      ]
     },
     {
      "title": "No sound",
      "steps": [
       "Check speakers or headphones are plugged in and switched on.",
       "Open Start > Settings > System > Sound.",
       "Under Output, choose the correct device.",
       "Make sure volume is up and not muted.",
       "Open Volume mixer and check the app is not muted."
      ],
      "check": "Steps are for Windows 11; check Windows 10 machines. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/hardware/audio/fix-sound-or-audio-problems-in-windows"
      ]
     },
     {
      "title": "Camera not working",
      "steps": [
       "Open any privacy cover on the camera.",
       "Close other apps that use the camera.",
       "Open Start > Settings > Privacy & security > Camera and turn camera access on.",
       "In Teams, check the correct camera is selected.",
       "Restart the computer."
      ],
      "check": "Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/teams/meetings/my-camera-isn-t-working-in-microsoft-teams"
      ]
     },
     {
      "title": "Microphone not working",
      "steps": [
       "Check the headset mute switch.",
       "In the meeting, make sure Mic is not crossed out.",
       "Open Settings > Privacy & security > Microphone and turn on access.",
       "Open Settings > System > Sound and choose your microphone under Input.",
       "Make a test call in Teams."
      ],
      "sources": [
       "https://support.microsoft.com/en-us/teams/meetings/my-microphone-isn-t-working-in-microsoft-teams"
      ]
     }
    ]
   },
   {
    "title": "Internet and Wi-Fi",
    "icon": "f1eb",
    "pages": [
     {
      "title": "No internet connection",
      "steps": [
       "Check whether colleagues have internet too.",
       "If you use a cable, unplug it and plug it in firmly.",
       "Check Wi-Fi is on and Airplane mode is off.",
       "Restart your computer.",
       "If others are also offline, call IT."
      ],
      "help": "Do not restart office network equipment yourself.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/fix-wi-fi-connection-issues-in-windows"
      ]
     },
     {
      "title": "Wi-Fi will not connect",
      "steps": [
       "Click the network icon on the taskbar and turn Wi-Fi on.",
       "Open Settings > Network & internet > Wi-Fi > Manage known networks.",
       "Select the office network and choose Forget.",
       "Connect again and enter the password.",
       "Restart the computer if it still fails."
      ],
      "check": "State the office Wi-Fi names and how staff get the password.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/fix-wi-fi-connection-issues-in-windows"
      ]
     },
     {
      "title": "Internet is slow",
      "steps": [
       "Close video streams and large downloads.",
       "Move closer to the Wi-Fi point or use a cable.",
       "If two bands are offered, try the other one.",
       "Compare with another device.",
       "Send IT the place and time."
      ],
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/fix-wi-fi-connection-issues-in-windows"
      ]
     }
    ]
   },
   {
    "title": "VPN and working from home",
    "icon": "f0c2",
    "pages": [
     {
      "title": "Connect to the company VPN",
      "steps": [
       "Connect to the internet first.",
       "Click the network icon on the taskbar and choose VPN, or open Settings > Network & internet > VPN.",
       "Select the company connection and click Connect.",
       "Enter your user name, password and any code.",
       "Check it shows Connected before opening SAP B1."
      ],
      "check": "VPN product unknown. Replace with the real app and steps. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/connect-to-a-vpn-in-windows"
      ]
     },
     {
      "title": "VPN will not connect",
      "steps": [
       "Check normal internet works.",
       "Check your user name, password and code.",
       "Disconnect, restart the computer and try again.",
       "Try a different network such as a phone hotspot.",
       "Send IT the exact error and the time."
      ],
      "check": "VPN product unknown; confirm hotspot use is allowed. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/connect-to-a-vpn-in-windows"
      ]
     },
     {
      "title": "VPN is connected but SAP B1 or shared folders do not open",
      "steps": [
       "Check the VPN still shows Connected.",
       "Disconnect and connect the VPN again.",
       "Close and reopen SAP B1 or the folder.",
       "Send IT the message and what you tried to open."
      ],
      "check": "Say whether remote users use SAP B1 over VPN or a remote desktop. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/connect-to-a-vpn-in-windows",
       "https://userapps.support.sap.com/sap/support/knowledge/en/3495200"
      ]
     },
     {
      "title": "Work safely from home",
      "steps": [
       "Use only a company-approved computer.",
       "Do not let family members use your work account.",
       "Lock the screen with Windows key + L when you step away.",
       "Avoid public Wi-Fi for work.",
       "Disconnect the VPN when you finish."
      ],
      "check": "Match this to the company remote work policy. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/connect-to-a-vpn-in-windows",
       "https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec"
      ]
     }
    ]
   },
   {
    "title": "Email, Outlook and Teams",
    "icon": "f0e0",
    "categories": [
     {
      "title": "Outlook",
      "icon": "f0e0",
      "pages": [
       {
        "title": "Outlook is not sending or receiving",
        "steps": [
         "Check the internet works.",
         "In classic Outlook, if it says Working Offline, open Send/Receive and click Work Offline to turn it off.",
         "In new Outlook, open View and click Sync.",
         "Check the Outbox for a very large message.",
         "Check whether your mailbox is full."
        ],
        "check": "Confirm the mail system and mailbox size.",
        "sources": [
         "https://support.microsoft.com/en-us/outlook/i-can-t-send-or-receive-messages-in-outlook"
        ]
       },
       {
        "title": "Attachment is too large",
        "steps": [
         "Remove the large attachment.",
         "Upload the file to the approved company cloud folder.",
         "Share a link with only the people who need it.",
         "Send the email again."
        ],
        "check": "Confirm size limit and approved sharing tool.",
        "sources": [
         "https://support.microsoft.com/en-us/outlook/i-can-t-send-or-receive-messages-in-outlook"
        ]
       },
       {
        "title": "Set an out-of-office reply",
        "steps": [
         "In classic Outlook, choose File > Automatic Replies. In new Outlook, open Settings > Accounts > Automatic Replies.",
         "Turn automatic replies on.",
         "Set the start and end time.",
         "Write a short message with a colleague to contact.",
         "Save."
        ],
        "check": "Try the steps on a real computer first.",
        "sources": [
         "https://support.microsoft.com/en-us/outlook/mail/how-to-set-up-out-of-office-automatic-replies-in-outlook"
        ]
       },
       {
        "title": "Add an email signature",
        "steps": [
         "In new Outlook, open Settings > Accounts > Signatures. In classic Outlook, open a new email and choose Signature > Signatures.",
         "Create a new signature.",
         "Type your name, job title and phone.",
         "Choose it for new emails and replies.",
         "Save."
        ],
        "check": "Give the standard signature format. Try the steps on a real computer first.",
        "sources": [
         "https://support.microsoft.com/en-us/outlook/mail/how-to-add-and-change-an-email-signature-in-outlook"
        ]
       }
      ]
     },
     {
      "title": "Teams",
      "icon": "f086",
      "pages": [
       {
        "title": "Join a meeting and check your sound",
        "steps": [
         "Open the meeting invite and click the Teams join link.",
         "Check the camera and microphone before joining.",
         "Click Join now.",
         "Mute yourself when not speaking.",
         "Use More audio settings if others cannot hear you."
        ],
        "check": "Confirm menu paths and button names on your version. Try the steps on a real computer first.",
        "sources": [
         "https://support.microsoft.com/en-us/teams/meetings/my-microphone-isn-t-working-in-microsoft-teams"
        ]
       },
       {
        "title": "Share your screen in a meeting",
        "steps": [
         "Close private windows and emails first.",
         "In the meeting controls, click Share.",
         "Choose one window or your whole screen.",
         "Turn on Include sound if the audience needs audio.",
         "Click Stop sharing when done."
        ],
        "check": "Try the steps on a real computer first.",
        "sources": [
         "https://support.microsoft.com/en-us/office/present-content-in-microsoft-teams-meetings-fcc2bf59-aecd-4481-8f99-ce55dd836ce8"
        ]
       }
      ]
     }
    ]
   },
   {
    "title": "Printers and scanners",
    "icon": "f02f",
    "pages": [
     {
      "title": "Printer is offline or not printing",
      "steps": [
       "Check the printer is on and has paper and no jam.",
       "Turn it off, wait 30 seconds and turn it on.",
       "Check you chose the correct printer.",
       "Open Start > Settings > Bluetooth & devices > Printers & scanners and open the print queue.",
       "Cancel your stuck jobs and print again."
      ],
      "help": "Send IT the printer name and its screen message.",
      "check": "Steps are for Windows 11; check Windows 10 machines.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/hardware/printer/troubleshooting-offline-printer-problems-in-windows"
      ]
     },
     {
      "title": "Set your default printer",
      "steps": [
       "Open Start > Settings > Bluetooth & devices > Printers & scanners.",
       "Turn off Let Windows manage my default printer.",
       "Click your usual printer.",
       "Click Set as default."
      ],
      "check": "Check SAP B1 print preferences too; SAP B1 may use its own printer choice.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/hardware/printer/troubleshooting-offline-printer-problems-in-windows"
      ]
     },
     {
      "title": "Add an office printer",
      "steps": [
       "Connect to the office network.",
       "Open Start > Settings > Bluetooth & devices > Printers & scanners.",
       "Next to Add a printer or scanner, click Add device.",
       "Choose the printer by its name.",
       "Print one test page."
      ],
      "help": "If it is not listed, send IT a ticket.",
      "check": "List printer names and locations. Drivers may need IT.",
      "sources": [
       "https://support.microsoft.com/en-us/windows/hardware/printer/troubleshooting-offline-printer-problems-in-windows"
      ]
     },
     {
      "title": "Scan a document",
      "steps": [
       "Put the page in the scanner or feeder.",
       "Open the scan app from Start, for example Windows Scan.",
       "Choose the scanner and PDF or picture.",
       "Click Scan.",
       "Find the file in the Scans folder under Pictures."
      ],
      "check": "Replace with the office scanner panel steps (scan to folder or email). Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/help/4026787/windows-10-scan-a-document-or-picture"
      ]
     }
    ]
   },
   {
    "title": "Passwords and security",
    "icon": "f132",
    "pages": [
     {
      "title": "Make a strong password",
      "steps": [
       "Use a long phrase that is hard to guess.",
       "Use a different password for each system.",
       "Do not write it on your desk or share it.",
       "Use the company-approved password manager if there is one.",
       "Change it at once if you think someone saw it."
      ],
      "check": "Insert the company password rules. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/security/protect-yourself-from-phishing"
      ]
     },
     {
      "title": "Set up two-step sign-in on your phone",
      "steps": [
       "Install Microsoft Authenticator from your phone's app store.",
       "On your computer, open your work account Security info page.",
       "Choose Add sign-in method, then Authenticator app.",
       "In the app, choose Add account, then Work or school account.",
       "Scan the code and approve the test request."
      ],
      "intro": "A second step protects your account even if your password leaks.",
      "check": "Only if the company uses Microsoft work accounts; otherwise replace. Try the steps on a real computer first.",
      "sources": [
       "https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-transfer-authenticator-new-phone"
      ]
     },
     {
      "title": "You got a new phone",
      "steps": [
       "Keep the old phone until the new one works.",
       "Open your work account Security info page.",
       "Add the Authenticator app on the new phone.",
       "Test a sign-in.",
       "Remove the old phone from Security info."
      ],
      "help": "If the old phone is gone and you cannot sign in, ask IT to reset your sign-in method.",
      "check": "Try the steps on a real computer first.",
      "sources": [
       "https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-transfer-authenticator-new-phone"
      ]
     },
     {
      "title": "A sign-in request you did not start",
      "steps": [
       "Do not approve it.",
       "Deny or ignore the request.",
       "Change your password.",
       "Tell IT right away with the time."
      ],
      "check": "Confirm the IT emergency contact. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/outlook/mail/phishing-and-suspicious-behavior-in-outlook"
      ]
     },
     {
      "title": "Spot and report a suspicious email",
      "steps": [
       "Look for urgency, prizes, odd invoices or requests for a password.",
       "Check the sender address carefully.",
       "Do not click links or open attachments.",
       "Select the message, choose Report, then Report phishing.",
       "If unsure, ask IT before acting."
      ],
      "check": "Confirm the Report button exists in your mail setup.",
      "sources": [
       "https://support.microsoft.com/en-us/outlook/mail/phishing-and-suspicious-behavior-in-outlook"
      ]
     },
     {
      "title": "You clicked a bad link or entered your password",
      "steps": [
       "Disconnect from Wi-Fi or unplug the network cable.",
       "Call IT immediately.",
       "From another safe device, change your password.",
       "Tell IT what you clicked and typed.",
       "If money or bank details are involved, tell Accounts too."
      ],
      "intro": "Act quickly; reporting early limits damage.",
      "check": "Add the IT emergency number. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/outlook/mail/phishing-and-suspicious-behavior-in-outlook",
       "https://support.microsoft.com/en-us/security/protect-yourself-from-phishing"
      ]
     },
     {
      "title": "A payment or bank change request by email",
      "steps": [
       "Do not pay or change bank details from the email alone.",
       "Call the person on a number you already have.",
       "Get written approval as company rules require.",
       "Report the email to IT."
      ],
      "intro": "Fraudsters copy bosses and vendors.",
      "check": "Add the finance verification rule. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/security/protect-yourself-from-phishing"
      ]
     },
     {
      "title": "Lost or stolen laptop or phone",
      "steps": [
       "Call IT immediately.",
       "Give the time, place and device type.",
       "Change your passwords from another device.",
       "Remove the lost device from your sign-in methods if you can.",
       "Report theft to the police if required."
      ],
      "check": "Say whether IT can remotely lock or wipe company devices. Try the steps on a real computer first.",
      "sources": [
       "https://support.microsoft.com/en-us/accounts-billing/security/find-and-lock-a-lost-windows-device"
      ]
     }
    ]
   }
  ]
JSON

base.update!(category_sorting_mode: 'manual') if base.categories.none?
sections.each do |section|
  top = category.call(section)
  add.call(top, section['pages'])
  Array(section['categories']).each { |data| add.call(category.call(data, top), data['pages']) }
end

Setting.set('hulas_setup', done)

puts "Done. #{added} help pages added, #{KnowledgeBase::Answer.count} in total."
