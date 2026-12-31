// The eligibility string is the exact Explore filter value, independent of degree names.
export const areas = {
  ICT:['technology','problemSolving'],
  Engineering:['problemSolving','learning'],
  Business:['communication','initiativeAndEnterprise'],
  Logistics:['planningAndOrganization','selfManagement'],
  'Creative Media':['teamwork','communication']
};

export const partners = {
  'sara.hr': ['Palm Digital Studio', 'Mobile products and accessibility research.'],
  'palm-contact': ['Palm Digital Studio', 'Mobile products and accessibility research.'],
  'eng-fatima': ['Palm Digital Studio', 'Mobile products and accessibility research.'],
  hamed: ['Pearl Systems', 'Network monitoring and data analytics.'],
  'inactive-partner':['Tide Consulting','Retail operations and inventory planning.'],
  'pending-partner':['Reef Design','Brand design and user research.']
};

export const people = [
  ['coordinator','Ghassan Alshajjar','coordinator'],
  ['eng-fatima','Eng. Fatima','industryPartner'],
  ['hamed','Hamed Sayed','industryPartner'],
  ['leena','Dr. Leena Abbas','supervisor'],
  ['noora','Noora Qassim','supervisor'],
  ['sami','Dr. Sami Khalid','supervisor'],
  ['dana','Dana Redha','student'],
  ['zainab','Zainab Mohamed','student'],
  ['fatima','Fatima Parker','student'],
  ['jude','Jude Ali','student'],
  ['sarah','Sarah Ahmed','student'],
  ['hiba','Hiba Hassan','student'],
  ['omar','Omar Salem','student'],
  ['maryam','Maryam Ali','student'],
  ['yusuf','Yusuf Jamal','student'],
  ['ahmed','Ahmed Hassan','student'],
  ['noor','Noor Ahmed','student'],
  ['ali','Ali Khalid','student'],
  ['mariam','Mariam Yusuf','student'],
  ['reema','Reema Saleh','student'],
  ['new-student','Laila Kareem','student'],
  ['new-supervisor','Dr. Ahmed Anwar','supervisor'],
  ['inactive-student','Amal Hasan','student'],
  ['inactive-supervisor','Dr. Rana Isa','supervisor'],
  ['inactive-partner','Nasser Ali','industryPartner'],
  ['pending-partner','Aisha Adel','industryPartner'],
  ['sara.hr','Sara Hassan','industryPartner'],
  ['palm-contact','Maha Hassan','industryPartner']
];

// Student, project, supervisor, zero-based current stage, state, days to deadline.
export const journeys = [
  ['dana','campus','leena',0,'pendingReview',2],
  ['zainab','network','noora',1,'inProgress',5],
  ['fatima','audit','leena',2,'inProgress',-3],
  ['jude','network','noora',3,'changesRequested',3],
  ['sarah','portal','leena',4,'pendingReview',1],
  ['hiba','sensors','noora',5,'inProgress',9],
  ['omar','library','leena',6,'inProgress',4],
  ['maryam','archive','noora',7,'completed',0],
  ['yusuf','archive','noora',7,'completed',0],
  ['ahmed','maps','leena',0,'inProgress',7]
];
export const assignments = Object.fromEntries(journeys.map(([uid,,sid])=>[uid,sid]));
Object.assign(assignments,{ali:'noora',noor:'leena',reema:'sami'});

const palm = 'eng-fatima';
const rows = [
  ['campus','Campus wayfinding app',palm,'ICT','Map accessible routes using SwiftUI and MapKit.'],
  ['network','Network monitoring dashboard','hamed','ICT','Analyse traffic in Python and build a SQL incident dashboard.'],
  ['audit','Accessibility audit',palm,'ICT','Test screen reader journeys with VoiceOver and document barriers.'],
  ['portal','Community services portal',palm,'ICT','Test an accessible appointment flow with residents.'],
  ['sensors','Air quality dashboard','hamed','ICT','Visualise sensor data with Python and Power BI.'],
  ['library','Library seat finder',palm,'ICT','Build a booking calendar and test conflict handling.'],
  ['archive','Clinic waiting time analytics','hamed','ICT','Build SQL reports for appointment waiting times.'],
  ['maps','Bus journey planner','hamed','ICT','Use route data to prototype accessible transfers.'],
  ['design','Accessible checkout redesign',palm,'Creative Media','Prototype a checkout in Figma and run usability testing.'],
  ['data','Data visualisation internship','hamed','ICT','Clean data with SQL and Python. Build reports in Power BI.'],
  ['mobile','iOS development internship',palm,'ICT','Use Swift, SwiftUI and Firebase to create a mobile events app.'],
  ['api','Booking API testing','hamed','ICT','Test REST endpoints with Postman and Python.'],
  ['solar','Solar energy monitoring','hamed','Engineering','Calibrate solar sensors and prototype using MATLAB.'],
  ['factory','Smart manufacturing','hamed','Engineering','Simulate a PLC production line using Siemens TIA Portal.'],
  ['cad','Water pump modelling',palm,'Engineering','Design a pump assembly with AutoCAD and SolidWorks.'],
  ['market','Retail market research',palm,'Business','Use Excel to analyse customer survey data and present recommendations.'],
  ['finance','Financial reporting','hamed','Business','Reconcile budgets using Excel and Power BI.'],
  ['sales','Sales forecasting',palm,'Business','Model pricing and demand in Excel.'],
  ['warehouse','Warehouse optimisation','hamed','Logistics','Plan inventory and picking routes with SAP.'],
  ['fleet','Fleet tracking',palm,'Logistics','Analyse GPS routes with ArcGIS and reduce idle time.'],
  ['freight','Freight planning','hamed','Logistics','Build a shipping schedule with Excel and SAP.'],
  ['brand','Museum brand identity',palm,'Creative Media','Design posters with Illustrator and Photoshop.'],
  ['film','Heritage documentary',palm,'Creative Media','Edit interviews in Premiere Pro and After Effects.'],
  ['draft','Traffic analysis toolkit','hamed','ICT','Write a Python tool to classify packet traces.'],
  ['summer','Summer graphics placement',palm,'Creative Media','Produce print layouts using InDesign.']
];
export const listings = Object.fromEntries(rows.map(([id,title,publisherID,eligibility,description])=>
  [id,{id,title,publisherID,eligibility,description}]));

export const applications = [
  ...journeys.map(([uid,id])=>[uid,id,'accepted']),
  ['noor','design','offered'],['noor','market','reviewing'],['noor','api','rejected'],
  ['noor','finance','declined'],['ali','data','submitted'],['ali','mobile','shortlisted'],
  ['ali','solar','withdrawn'],['mariam','market','submitted'],['mariam','sales','draft'],
  ['reema','brand','shortlisted'],['reema','film','submitted']
];
export const stageInfo = [
  ['launch','Project proposal','Define the problem, scope, risks and learning goals.','Project proposal PDF'],
  ['orbit','Biweekly reflection 1','Explain your research and the first design decisions.','Reflection and optional evidence'],
  ['firstContact','Biweekly reflection 2','Show the first prototype and explain your contribution.','Reflection and prototype evidence'],
  ['checkpoint','Biweekly reflection 3','Summarise testing and prioritise fixes.','Reflection and test results'],
  ['alignment','Biweekly reflection 4','Review partner feedback and remaining delivery risks.','Reflection and optional evidence'],
  ['finalOrbit','Thesis & ES Reflection','Evaluate the project and reflect on your employability skills.','Thesis and reflection PDF'],
  ['landing','Demo and Viva Voce','Explain the finished solution and prepare for questions.','Presentation PDF']
];
