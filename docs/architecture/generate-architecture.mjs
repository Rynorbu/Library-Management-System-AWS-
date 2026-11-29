// Generates the CST Library architecture (as deployed by infra/ with demo.tfvars) as an "aws-architecture-lab" v2 draft.
// Usage: node docs/architecture/generate-architecture.mjs docs/architecture/library-architecture.json
import { writeFileSync } from 'node:fs';

const out = process.argv[2];

// ---------- helpers ----------
const ipToInt = (ip) => ip.split('.').reduce((a, o) => a * 256 + Number(o), 0);
const intToIp = (n) => [24, 16, 8, 0].map((s) => Math.floor(n / 2 ** s) % 256).join('.');
function subnetInfo(cidr) {
  const [base, bits] = cidr.split('/');
  const total = 2 ** (32 - Number(bits));
  const b = ipToInt(base);
  const last = b + total - 1;
  return {
    totalAddresses: total,
    usableHosts: total - 5,
    reservedAddresses: [
      { ip: intToIp(b), offset: 0, role: 'Network Address', description: 'First address in the subnet. Identifies the network itself.' },
      { ip: intToIp(b + 1), offset: 1, role: 'VPC Router', description: 'Reserved by AWS for the default VPC router / subnet gateway.' },
      { ip: intToIp(b + 2), offset: 2, role: 'Amazon-Provided DNS', description: 'Reserved by AWS for the DNS resolver (Route 53 Resolver / AmazonProvidedDNS).' },
      { ip: intToIp(b + 3), offset: 3, role: 'AWS Future Use', description: 'Reserved by AWS for potential future internal functionality.' },
      { ip: intToIp(last), offset: total - 1, role: 'Network Broadcast Address', description: 'Last address in the subnet. AWS does not support broadcast in a VPC, but reserves the address.' },
    ],
    usableRange: { start: intToIp(b + 4), end: intToIp(last - 1) },
  };
}

const CATEGORY = {
  user: 'Client / Ingress',
  cloudfront: 'Networking & Content Delivery',
  waf: 'Security, Identity & Compliance',
  internet_gateway: 'Networking & Content Delivery',
  nat_gateway: 'Networking & Content Delivery',
  alb: 'Networking & Content Delivery',
  ec2: 'Compute',
  ec2_auto_scaling: 'Compute',
  elastic_beanstalk: 'Compute',
  privatelink: 'Networking & Content Delivery',
  elasticache: 'Databases',
  rds: 'Databases',
  s3: 'Storage',
  s3_gateway_endpoint: 'Networking & Content Delivery',
  route_tables: 'Networking & Content Delivery',
  secrets_manager: 'Security, Identity & Compliance',
  sqs: 'Integration & Messaging',
  lambda: 'Compute',
  ses: 'Business Applications',
  eventbridge_scheduler: 'Integration & Messaging',
  cloudwatch: 'Management & Governance',
  sns: 'Integration & Messaging',
  iam: 'Security, Identity & Compliance',
  github: 'Third-Party & External',
  budgets: 'Cloud Financial Management',
};

const nodes = [];
const edges = [];

function boundary(id, x, y, w, h, data, z) {
  nodes.push({
    id, type: 'boundaryNode', position: { x, y },
    data: { ...data, width: w, height: h, isSimulating: false, simulationStatus: 'idle' },
    style: { width: w, height: h }, draggable: true, selectable: true, zIndex: z,
    measured: { width: w, height: h }, selected: false, width: w, height: h,
  });
}

function subnet(id, label, type, cidr, az, routeTable, x, y, w, h) {
  boundary(id, x, y, w, h, { label, boundaryType: type, cidr, ...subnetInfo(cidr), az, routeTable }, -3);
}

function sg(id, label, x, y, rules, allowedProtocols) {
  const data = { label, boundaryType: 'security_group' };
  if (rules) data.securityGroupRules = rules;
  if (allowedProtocols) data.allowedProtocols = allowedProtocols;
  boundary(id, x, y, 240, 120, data, -4);
}

function svc(id, serviceId, label, x, y, opts = {}) {
  const { az = 'Edge / Global', subnet = 'global', replicas = 1, multiAz = false, sgs, notes, config, h = 98 } = opts;
  const data = {
    serviceId, label, category: CATEGORY[serviceId], health: 'healthy', az, subnet, replicas, multiAz,
    width: 140, height: h, isSimulating: false, simulationStatus: 'idle',
  };
  if (sgs) data.securityGroupIds = sgs;
  if (notes) data.notes = notes;
  if (config) data.customConfig = config;
  nodes.push({
    id, type: 'serviceNode', position: { x, y }, data, zIndex: 10,
    measured: { width: 140, height: h }, style: { width: 140, height: h }, selected: false, dragging: false,
  });
}

const HANDLES = {
  r: ['source-right', 'target-left'],
  l: ['source-left', 'target-right'],
  d: ['source-bottom', 'target-top'],
  u: ['source-top', 'target-bottom'],
  ur: ['source-top', 'target-left'],
  dr: ['source-bottom', 'target-left'],
  dl: ['source-bottom', 'target-right'],
  dd: ['source-bottom', 'target-bottom'],
  uu: ['source-top', 'target-top'],
};

function edge(source, target, dir, protocol, relationship, description, opts = {}) {
  const { critical = relationship === 'request', async = ['event', 'telemetry', 'async'].includes(relationship), step } = opts;
  const [sh, th] = HANDLES[dir];
  let id = `edge-${source}-${target}`;
  if (edges.some((e) => e.id === id)) id += `-${edges.length}`;
  edges.push({
    zIndex: 1000, source, sourceHandle: sh, target, targetHandle: th, id, type: 'custom',
    markerEnd: { type: 'arrowclosed', color: '#94A3B8' },
    data: {
      relationship, protocol, lineStyle: 'straight',
      // transport as the simulator derives it: SQL/gRPC ride on TCP, DNS on UDP, other app protocols on HTTPS
      transport: ['HTTP', 'HTTPS', 'TCP'].includes(protocol) ? protocol : protocol === 'DNS' ? 'UDP' : ['SQL', 'gRPC'].includes(protocol) ? 'TCP' : 'HTTPS',
      interactionType: async ? 'asynchronous' : 'synchronous',
      isCriticalDependency: critical, timeoutMs: 2500, isSimulating: false, isFailing: false,
      flowStatus: 'idle', description,
      ...(step ? { stepNumber: step } : {}),
    },
  });
}

// ============================================================================
// Layout (matches what Terraform deployed, demo configuration):
//   - edge services above / left of the VPC
//   - VPC: 3 tiers x 2 AZs; every resource sits inside the security group attached to it
//     (a security group is drawn once per subnet, as in AWS reference diagrams)
//   - route tables + S3 gateway endpoint below the VPC
//   - regional / serverless services on the right
// ============================================================================

// Security group box drawn around a service node (node is 140 wide)
function sgAround(id, label, nodeX, nodeY, nodeH, rules, allowedProtocols) {
  const data = { label, boundaryType: 'security_group' };
  if (rules) data.securityGroupRules = rules;
  if (allowedProtocols) data.allowedProtocols = allowedProtocols;
  boundary(id, nodeX - 20, nodeY - 44, 180, nodeH + 66, data, -2);
}

const R_APP = { inbound: [{ protocol: 'HTTP', portRange: '8080', source: { type: 'securityGroup', securityGroupId: 'sg-alb' } }], outbound: [{ protocol: 'All', portRange: 'All', source: { type: 'cidr', cidr: '0.0.0.0/0' } }] };
const R_DB = { inbound: [{ protocol: 'SQL', portRange: '5432', source: { type: 'securityGroup', securityGroupId: 'sg-app' } }], outbound: [] };
const R_CACHE = { inbound: [{ protocol: 'TCP', portRange: '6379', source: { type: 'securityGroup', securityGroupId: 'sg-app' } }], outbound: [] };
const R_VPCE = { inbound: [{ protocol: 'HTTPS', portRange: '443', source: { type: 'securityGroup', securityGroupId: 'sg-app' } }], outbound: [] };

// ---------- VPC + 6 subnets ----------
boundary('box-vpc', 60, 40, 1460, 1060, { label: 'Library VPC  10.0.0.0/16  (ap-south-1 Mumbai, 2 Availability Zones)', boundaryType: 'vpc', cidr: '10.0.0.0/16' }, -5);
const PUB_RT = 'library-public-rt: 0.0.0.0/0 -> library-igw';
const APP_RT_A = 'library-private-app-a-rt: 0.0.0.0/0 -> NAT-A; S3 prefix list -> S3 gateway endpoint';
const APP_RT_B = 'library-private-app-b-rt: 0.0.0.0/0 -> NAT-B; S3 prefix list -> S3 gateway endpoint';
const DB_RT = 'library-db-rt: local only (no internet route)';
subnet('box-public-a', 'Public subnet A  10.0.0.0/19  (ap-south-1a)', 'public_subnet', '10.0.0.0/19', 'AZ-A', PUB_RT, 90, 80, 680, 270);
subnet('box-public-b', 'Public subnet B  10.0.32.0/19  (ap-south-1b)', 'public_subnet', '10.0.32.0/19', 'AZ-B', PUB_RT, 800, 80, 690, 270);
subnet('box-app-a', 'Private app subnet A  10.0.64.0/19  (ap-south-1a)', 'private_subnet', '10.0.64.0/19', 'AZ-A', APP_RT_A, 90, 380, 680, 380);
subnet('box-app-b', 'Private app subnet B  10.0.96.0/19  (ap-south-1b)', 'private_subnet', '10.0.96.0/19', 'AZ-B', APP_RT_B, 800, 380, 690, 380);
subnet('box-db-a', 'Private DB subnet A  10.0.128.0/19  (ap-south-1a)', 'private_subnet', '10.0.128.0/19', 'AZ-A', DB_RT, 90, 790, 680, 280);
subnet('box-db-b', 'Private DB subnet B  10.0.160.0/19  (ap-south-1b)', 'private_subnet', '10.0.160.0/19', 'AZ-B', DB_RT, 800, 790, 690, 280);

// ---------- edge / ingress (outside the VPC) ----------
svc('node-user', 'user', 'Students & Librarians (browser)', -540, -160, {
  notes: 'Open https://d2cv9uchj7nxsw.cloudfront.net. No custom domain, so no Route 53 / ACM (with a domain: Route 53 alias + ACM certificate in us-east-1 on CloudFront). Cover images are downloaded directly from S3 with 1-hour presigned URLs.',
});
svc('node-waf', 'waf', 'AWS WAF web ACL library-cdn (on CloudFront)', -280, -330, {
  notes: 'Global (CLOUDFRONT scope) web ACL attached to the distribution, so attacks are blocked at the edge before they reach the VPC. Rules: block-internal-without-token (/api/internal/* needs x-internal-token), rate-limit-per-ip (3000 requests / 5 min), AWSManagedRulesCommonRuleSet, AWSManagedRulesSQLiRuleSet.',
  config: { scope: 'CLOUDFRONT', rules: ['block-internal-without-token', 'rate-limit-per-ip (3000 / 5 min)', 'AWSManagedRulesCommonRuleSet', 'AWSManagedRulesSQLiRuleSet'] },
});
svc('node-cf', 'cloudfront', 'Amazon CloudFront (HTTPS, *.cloudfront.net)', -280, -160, {
  notes: 'Viewer HTTPS with the default CloudFront certificate, HTTP redirected to HTTPS. Default behaviour -> ALB origin (CachingDisabled + AllViewer); /assets/* cached (CachingOptimized). PriceClass_200 (includes India edge locations). Origin = the Elastic Beanstalk domain over HTTP 80.',
  config: { behaviors: [{ path: 'Default (*)', cachePolicy: 'CachingDisabled', originRequestPolicy: 'AllViewer' }, { path: '/assets/*', cachePolicy: 'CachingOptimized' }], origin: 'cst-library-<name>.ap-south-1.elasticbeanstalk.com (HTTP 80)', certificate: 'Default *.cloudfront.net', priceClass: 'PriceClass_200' },
});

// ---------- public tier ----------
svc('node-igw', 'internet_gateway', 'Internet Gateway library-igw', -10, 80, {
  az: 'Multi-AZ', subnet: 'global', multiAz: true,
  notes: 'Attached to the VPC (drawn on the VPC border). Public route table: 0.0.0.0/0 -> IGW.',
});
svc('node-alb', 'alb', 'Application Load Balancer (public, AZ-A + AZ-B)', 600, 180, {
  az: 'Multi-AZ', subnet: 'public', replicas: 2, multiAz: true, sgs: ['sg-alb'], h: 116,
  notes: 'Created by Elastic Beanstalk in both public subnets. HTTP 80 listener -> target port 8080, health check /api/health (also checks the DB). Access logs -> s3://library-logs-<account>/alb. Its security group sg-alb only accepts CloudFront (managed prefix list com.amazonaws.global.cloudfront.origin-facing), so nobody can bypass CloudFront and WAF.',
  config: { listeners: ['HTTP 80 (from CloudFront only)'], targetPort: 8080, healthCheckPath: '/api/health', accessLogs: 's3://library-logs-<account>/alb', subnets: ['public-a', 'public-b'] },
});
sgAround('sg-alb', 'sg-alb: HTTP 80 from CloudFront prefix list only', 600, 180, 116, null, ['HTTP']);
svc('node-nat-a', 'nat_gateway', 'NAT Gateway A (outbound only)', 330, 235, {
  az: 'AZ-A', subnet: 'public',
  notes: 'Elastic IP library-nat-a. Outbound internet for private app subnet A (EB agent, SES API, Open Library ISBN lookup). Removed overnight by pause.ps1.',
  config: { elasticIp: 'library-nat-a' },
});
svc('node-nat-b', 'nat_gateway', 'NAT Gateway B (outbound only)', 1150, 235, {
  az: 'AZ-B', subnet: 'public',
  notes: 'Elastic IP library-nat-b. Each AZ has its own exit, so losing AZ-A does not cut AZ-B off the internet. Route: NAT-B -> Internet Gateway.',
  config: { elasticIp: 'library-nat-b' },
});

// ---------- app tier (row 1: endpoints + instances, row 2: cache + Auto Scaling) ----------
const ROW1 = 450;
const ROW2 = 625;
svc('node-vpce-secrets', 'privatelink', 'Interface endpoint: Secrets Manager', 380, ROW1, {
  az: 'AZ-A', subnet: 'private', sgs: ['sg-endpoints'],
  notes: 'com.amazonaws.ap-south-1.secretsmanager, private DNS on, ENIs in both private app subnets. The app reads the DB credentials through it at start-up.',
  config: { type: 'Interface', endpointService: 'secrets_manager', awsServiceName: 'com.amazonaws.ap-south-1.secretsmanager', privateDns: true, subnets: ['private-app-a', 'private-app-b'] },
});
sgAround('sg-endpoints', 'sg-endpoints: HTTPS 443 from sg-app', 380, ROW1, 98, R_VPCE);
svc('node-ec2-a', 'ec2', 'EC2 instance A (Elastic Beanstalk, Node.js 22)', 600, ROW1, {
  az: 'AZ-A', subnet: 'private', sgs: ['sg-app'], h: 110,
  notes: 'Express API + React build on Node.js 22 / Amazon Linux 2023, t3.micro. No public IP, no SSH key, IMDSv2 only. Instance profile library-ec2-role (least privilege). Security groups: library-app (sg-app) plus the default group Elastic Beanstalk adds (awseb-...-AWSEBSecurityGroup), which has the same single rule: 8080 from sg-alb.',
  config: { instanceType: 't3.micro', platform: 'Node.js 22 on 64bit Amazon Linux 2023', instanceProfile: 'library-ec2-role', port: 8080, publicIp: 'none', imds: 'v2 only' },
});
sgAround('sg-app', 'sg-app: HTTP 8080 from sg-alb', 600, ROW1, 110, R_APP);
svc('node-ec2-b', 'ec2', 'EC2 instance B (Elastic Beanstalk, Node.js 22)', 830, ROW1, {
  az: 'AZ-B', subnet: 'private', sgs: ['sg-app'], h: 110,
  notes: 'Second instance of the same Auto Scaling group, in AZ-B. Same security groups: sg-app plus the Elastic Beanstalk default group (8080 from sg-alb only).',
  config: { instanceType: 't3.micro', platform: 'Node.js 22 on 64bit Amazon Linux 2023', instanceProfile: 'library-ec2-role', port: 8080, publicIp: 'none', imds: 'v2 only' },
});
sgAround('sg-app-b', 'sg-app: HTTP 8080 from sg-alb', 830, ROW1, 110, R_APP);
svc('node-vpce-sqs', 'privatelink', 'Interface endpoint: SQS', 1060, ROW1, {
  az: 'AZ-B', subnet: 'private', sgs: ['sg-endpoints'],
  notes: 'com.amazonaws.ap-south-1.sqs, private DNS on, ENIs in both private app subnets. Email events reach SQS without the NAT Gateway.',
  config: { type: 'Interface', endpointService: 'sqs', awsServiceName: 'com.amazonaws.ap-south-1.sqs', privateDns: true, subnets: ['private-app-a', 'private-app-b'] },
});
sgAround('sg-endpoints-c', 'sg-endpoints: HTTPS 443 from sg-app', 1060, ROW2, 98, R_VPCE);
svc('node-vpce-cw', 'privatelink', 'Interface endpoints: CloudWatch Logs + Monitoring', 1060, ROW2, {
  az: 'AZ-B', subnet: 'private', sgs: ['sg-endpoints'],
  notes: 'com.amazonaws.ap-south-1.logs and .monitoring, private DNS on, ENIs in both private app subnets. App logs and metrics stay inside the VPC.',
  config: { type: 'Interface', endpointService: 'cloudwatch', awsServiceName: 'com.amazonaws.ap-south-1.logs + .monitoring', privateDns: true, subnets: ['private-app-a', 'private-app-b'] },
});
sgAround('sg-endpoints-b', 'sg-endpoints: HTTPS 443 from sg-app', 1060, ROW1, 98, R_VPCE);
svc('node-cache', 'elasticache', 'Amazon ElastiCache (Valkey 8): catalogue cache', 380, ROW2, {
  az: 'AZ-A', subnet: 'private', sgs: ['sg-cache'],
  notes: 'library-cache, cache.t4g.micro, encrypted in transit (rediss://) and at rest. If it is unavailable the app falls back to an in-memory cache, so it is not a single point of failure.',
  config: { nodeType: 'cache.t4g.micro', engine: 'Valkey 8.0', transitEncryption: true, atRestEncryption: true, replicas: 0 },
});
sgAround('sg-cache', 'sg-cache: TCP 6379 from sg-app', 380, ROW2, 98, R_CACHE);
svc('node-asg', 'ec2_auto_scaling', 'EC2 Auto Scaling group (min 2, max 4, CPU 70 %)', 1280, ROW1, {
  az: 'Multi-AZ', subnet: 'private', replicas: 2, multiAz: true,
  notes: 'Managed by Elastic Beanstalk. Min 2 / max 4 instances across both AZs: scale out above 70 % CPU, in below 25 %. Replaces a failed instance automatically (tested by terminating one).',
  config: { asg: { memberIds: ['node-ec2-a', 'node-ec2-b'], min: 2, max: 4, desired: 2 }, scaling: { metric: 'CPUUtilization', upper: 70, lower: 25 } },
});

// ---------- data tier ----------
const ROW_DB = 860;
svc('node-rds-a', 'rds', 'Amazon RDS PostgreSQL 16: primary', 600, ROW_DB, {
  az: 'AZ-A', subnet: 'private', multiAz: true, sgs: ['sg-db'],
  notes: 'library-db, db.t4g.micro, gp3 20 GiB, encrypted, not publicly accessible, database librarydb. Reservations use BEGIN; SELECT ... FOR UPDATE; COMMIT so the last copy goes to exactly one student (tested with 30 concurrent students). Read replica: supported by the code and Terraform, not deployed (AWS Free plan instance limit).',
  config: { engine: 'postgres 16', instanceClass: 'db.t4g.micro', storage: 'gp3 20 GiB', multiAz: true, publiclyAccessible: false, encrypted: true, database: 'librarydb' },
});
sgAround('sg-db', 'sg-db: PostgreSQL 5432 from sg-app', 600, ROW_DB, 98, R_DB);
svc('node-rds-b', 'rds', 'RDS Multi-AZ standby (synchronous, automatic failover)', 830, ROW_DB, {
  az: 'AZ-B', subnet: 'private', multiAz: true,
  notes: 'Replication target only: AWS manages the synchronous replication from the primary (it does not pass through your security groups). sg-db is attached to the instance and applies to clients if it becomes the primary after a failover. Not readable. Takes over automatically (same endpoint) if the primary or AZ-A fails.',
});
sgAround('sg-db-b', 'sg-db: PostgreSQL 5432 from sg-app', 830, ROW_DB, 98, R_DB);

// ---------- below the VPC: route tables + S3 gateway endpoint ----------
svc('node-rt-public', 'route_tables', 'library-public-rt: 0.0.0.0/0 -> IGW', 120, 1140, {
  notes: 'Associated with public-a and public-b.',
});
svc('node-rt-db', 'route_tables', 'library-db-rt: local only', 330, 1140, {
  notes: 'Associated with private-db-a and private-db-b. No route to the internet.',
});
svc('node-rt-app-a', 'route_tables', 'library-private-app-a-rt: -> NAT-A, S3 endpoint', 540, 1140, {
  notes: 'Associated with private-app-a. 0.0.0.0/0 -> NAT-A; S3 prefix list -> S3 gateway endpoint.',
});
svc('node-rt-app-b', 'route_tables', 'library-private-app-b-rt: -> NAT-B, S3 endpoint', 750, 1140, {
  notes: 'Associated with private-app-b. 0.0.0.0/0 -> NAT-B; S3 prefix list -> S3 gateway endpoint.',
});
svc('node-s3-gw', 's3_gateway_endpoint', 'S3 gateway endpoint (free)', 645, 1300, {
  notes: 'Cover uploads and presigning from the instances reach S3 without the NAT Gateway.',
  config: { type: 'Gateway', service: 'com.amazonaws.ap-south-1.s3', routeTables: ['library-private-app-a-rt', 'library-private-app-b-rt'] },
});

// ---------- regional services (right) ----------
svc('node-secrets', 'secrets_manager', 'AWS Secrets Manager: library/db', 1620, 60, {
  notes: 'Database credentials {username, password, host, port, dbname}. Read by the app at start-up through the interface endpoint; never in code or Git.',
});
svc('node-scheduler', 'eventbridge_scheduler', 'EventBridge Scheduler: library-daily (08:00 Asia/Thimphu)', 1840, 60, {
  notes: 'cron(0 8 * * ? *) in Asia/Thimphu, 2 retries, role library-scheduler-role.',
  config: { schedule: 'cron(0 8 * * ? *)', timezone: 'Asia/Thimphu', target: 'library-daily-reminders', retries: 2 },
});
svc('node-lambda-reminders', 'lambda', 'AWS Lambda: library-daily-reminders', 2060, 60, {
  notes: 'Node.js 22, arm64, outside the VPC. Calls POST /api/internal/jobs/daily with the internal token: expires uncollected holds, promotes the waitlist, queues pickup / due / overdue reminders.',
  config: { runtime: 'nodejs22.x', architecture: 'arm64', timeoutSeconds: 30, vpc: 'none' },
});
svc('node-sqs', 'sqs', 'Amazon SQS: library-notifications', 1620, 220, {
  notes: 'Standard queue, visibility timeout 180 s (6 x the Lambda timeout), retention 4 days, redrive to the DLQ after 3 receives. The app publishes after COMMIT (outbox), so the student never waits for email.',
  config: { queue: 'library-notifications', visibilityTimeoutSeconds: 180, maxReceiveCount: 3 },
});
svc('node-lambda-notifier', 'lambda', 'AWS Lambda: library-notifier', 1840, 220, {
  notes: 'Node.js 22, arm64, outside the VPC. SQS trigger, batch 10, ReportBatchItemFailures. Sends with SES, logs email_sent / email_failed, reports the status to /api/internal/notifications/:id/status.',
  config: { runtime: 'nodejs22.x', architecture: 'arm64', timeoutSeconds: 30, trigger: 'SQS library-notifications (batch 10, partial batch failures)', vpc: 'none' },
});
svc('node-ses', 'ses', 'Amazon SES (verified sender)', 2060, 220, {
  notes: 'Verified sender and demo recipients (SES sandbox).',
});
svc('node-inbox', 'user', 'Student inbox (email)', 2280, 220, {
  notes: 'Reservation confirmations, "now available", pickup / due / overdue reminders.',
});
svc('node-dlq', 'sqs', 'Amazon SQS: library-notifications-dlq', 1620, 380, {
  notes: 'Messages that failed 3 times are kept 14 days for inspection. Alarm library-email-dlq fires at >= 1 message.',
  config: { queue: 'library-notifications-dlq', retentionDays: 14 },
});
svc('node-cloudwatch', 'cloudwatch', 'Amazon CloudWatch (logs, metrics, alarms, dashboard)', 1620, 540, {
  notes: 'Dashboard cst-library. EB instance logs streamed (14 days) and Lambda logs. Alarms: unhealthy-hosts, alb-5xx, ec2-cpu, rds-cpu, rds-storage, email-dlq, lambda-errors.',
});
svc('node-sns', 'sns', 'Amazon SNS: library-alerts', 1840, 540, {
  notes: 'Email subscription for the project owner; alarm and OK notifications.',
});
svc('node-team', 'user', 'Project owner (alarm + budget emails)', 2060, 540);
svc('node-budgets', 'budgets', 'AWS Budgets: cst-library-monthly', 2280, 540, {
  notes: 'Monthly cost budget with email alerts. All project resources are tagged Project = cst-library.',
});
svc('node-eb', 'elastic_beanstalk', 'AWS Elastic Beanstalk: cst-library-prod', 1620, 700, {
  notes: 'Manages the ALB, Auto Scaling group and EC2 instances. Enhanced health, managed platform updates (Sun 20:00), rolling with additional batch (batch size 1), logs streamed to CloudWatch.',
  config: { application: 'cst-library', environment: 'cst-library-prod', deploymentPolicy: 'RollingWithAdditionalBatch', managedPlatformUpdates: true },
});
svc('node-github', 'github', 'GitHub Actions (CI/CD)', 1840, 700, {
  notes: 'On push to main: API tests against PostgreSQL 16 (must pass) -> build -> package -> upload to the artifacts bucket -> new EB version -> rolling deploy -> verify the new version is live (else rolled back) -> smoke test /api/health -> update both Lambdas. Signs in with OIDC role github-actions-library-deploy: no AWS keys stored in GitHub.',
});
svc('node-iam', 'iam', 'AWS IAM (least-privilege roles, GitHub OIDC)', 2060, 700, {
  notes: 'library-ec2-role (one secret, one queue, covers/* only), library-eb-service-role, library-notifier-role (SQS + SES), library-reminders-role, library-scheduler-role, github-actions-library-deploy (OIDC). Built by an IAM user, not root. Infrastructure: Terraform.',
  config: { instanceRole: 'library-ec2-role', deployRole: 'github-actions-library-deploy (OIDC)' },
});
svc('node-s3', 's3', 'Amazon S3: library-covers (private)', 1620, 1300, {
  notes: 'Block Public Access on, SSE encryption. The app uploads to covers/ and returns 1-hour presigned GET URLs; browsers download covers directly from S3.',
  config: { bucket: 'library-covers-<account>', publicAccess: 'blocked', presignedUrlTtlSeconds: 3600 },
});
svc('node-s3-logs', 's3', 'Amazon S3: library-logs (ALB access logs)', 1150, -170, {
  notes: 'ALB access logs under alb/. Lifecycle: Glacier after 30 days, deleted after 365 days.',
  config: { bucket: 'library-logs-<account>', lifecycle: ['-> GLACIER after 30 days', 'expire after 365 days'] },
});
svc('node-s3-artifacts', 's3', 'Amazon S3: library-artifacts (app versions)', 2060, 1300, {
  notes: 'Elastic Beanstalk source bundles uploaded by Terraform and GitHub Actions.',
});

// ---------- edges: request path (Reserve a book) ----------
edge('node-user', 'node-cf', 'r', 'HTTPS', 'request', '1. Student opens the site over HTTPS; CloudFront ends TLS', { step: 1 });
edge('node-waf', 'node-cf', 'd', 'HTTPS', 'dependency', '2. WAF inspects every request at the edge (attacks, SQLi, rate limit, internal API)', { critical: false });
edge('node-cf', 'node-igw', 'dr', 'HTTP', 'request', '3. Pages and /api/* forwarded to the ALB origin (HTTP 80 inside AWS)', { step: 2 });
edge('node-igw', 'node-alb', 'r', 'HTTP', 'request', '4. Only CloudFront can reach the ALB (sg-alb = CloudFront prefix list)', { step: 3 });
edge('node-alb', 'node-ec2-a', 'd', 'HTTP', 'request', '5. ALB -> healthy instance in AZ-A (port 8080, allowed by sg-app)', { step: 4 });
edge('node-alb', 'node-ec2-b', 'd', 'HTTP', 'request', '5. ALB -> healthy instance in AZ-B (port 8080, allowed by sg-app)', { step: 4 });
edge('node-ec2-a', 'node-cache', 'dl', 'TCP', 'request', '6. Catalogue reads from ElastiCache (6379, TLS)', { critical: false });
edge('node-ec2-b', 'node-cache', 'dl', 'TCP', 'request', '6. Catalogue reads from ElastiCache (6379, TLS)', { critical: false });
edge('node-ec2-a', 'node-rds-a', 'd', 'SQL', 'request', '7. Reservation transaction: SELECT ... FOR UPDATE, insert reservation + outbox row, COMMIT (5432)', { step: 5 });
edge('node-ec2-b', 'node-rds-a', 'd', 'SQL', 'request', '7. Writes always go to the primary (5432)', { step: 5 });
edge('node-rds-a', 'node-rds-b', 'r', 'TCP', 'replication', '8. Synchronous replication to the Multi-AZ standby', { critical: false });

// ---------- edges: AWS APIs through the interface endpoints ----------
edge('node-ec2-a', 'node-vpce-secrets', 'l', 'HTTPS', 'dependency', 'Start-up: read the DB credentials (443, allowed by sg-endpoints)', { critical: false });
edge('node-vpce-secrets', 'node-secrets', 'uu', 'HTTPS', 'dependency', 'Secrets Manager API over the private endpoint', { critical: false });
edge('node-ec2-b', 'node-vpce-sqs', 'r', 'HTTPS', 'request', '6. After COMMIT the app sends the email event to SQS (443, allowed by sg-endpoints)', { critical: false, step: 6 });
edge('node-vpce-sqs', 'node-sqs', 'uu', 'HTTPS', 'request', '6. SQS API over the private endpoint', { critical: false });
edge('node-ec2-b', 'node-vpce-cw', 'dr', 'HTTPS', 'telemetry', 'App logs and metrics (443, allowed by sg-endpoints)', { critical: false });
edge('node-vpce-cw', 'node-cloudwatch', 'r', 'HTTPS', 'telemetry', 'CloudWatch Logs + metrics over the private endpoint', { critical: false });

// ---------- edges: outbound internet ----------
edge('node-ec2-a', 'node-nat-a', 'u', 'HTTPS', 'request', 'Outbound only (EB agent, SES API, ISBN lookup) via NAT-A', { critical: false });
edge('node-ec2-b', 'node-nat-b', 'u', 'HTTPS', 'request', 'Outbound only via NAT-B (own exit per AZ)', { critical: false });
edge('node-nat-a', 'node-igw', 'l', 'HTTPS', 'request', 'NAT-A -> Internet Gateway -> internet', { critical: false });
edge('node-nat-b', 'node-igw', 'uu', 'HTTPS', 'request', 'NAT-B -> Internet Gateway -> internet', { critical: false });

// ---------- edges: S3 ----------
edge('node-rt-app-a', 'node-s3-gw', 'd', 'TCP', 'dependency', 'S3 prefix list -> gateway endpoint', { critical: false });
edge('node-rt-app-b', 'node-s3-gw', 'd', 'TCP', 'dependency', 'S3 prefix list -> gateway endpoint', { critical: false });
edge('node-s3-gw', 'node-s3', 'r', 'HTTPS', 'request', '10. Cover upload (PutObject) without the NAT; browsers then fetch covers with presigned URLs', { critical: false });

// ---------- edges: email pipeline + daily jobs ----------
edge('node-sqs', 'node-lambda-notifier', 'r', 'HTTPS', 'event', '11. SQS triggers the notifier Lambda (batch 10)');
edge('node-lambda-notifier', 'node-ses', 'r', 'HTTPS', 'event', '12. Email sent through SES');
edge('node-ses', 'node-inbox', 'r', 'SMTP', 'event', '13. Delivered to the student', { critical: false });
edge('node-sqs', 'node-dlq', 'd', 'HTTPS', 'event', 'After 3 failed attempts -> dead-letter queue', { critical: false });
edge('node-lambda-notifier', 'node-cf', 'uu', 'HTTPS', 'request', '14. Lambda reports sent / failed to the app (internal token, via CloudFront)', { critical: false });
edge('node-scheduler', 'node-lambda-reminders', 'r', 'HTTPS', 'event', 'Every day 08:00 Asia/Thimphu');
edge('node-lambda-reminders', 'node-cf', 'uu', 'HTTPS', 'request', 'POST /api/internal/jobs/daily (internal token): holds, waitlist, reminders', { critical: false });

// ---------- edges: monitoring ----------
edge('node-dlq', 'node-cloudwatch', 'd', 'HTTPS', 'telemetry', 'Alarm library-email-dlq (>= 1 message)', { critical: false });
edge('node-cloudwatch', 'node-sns', 'r', 'HTTPS', 'event', 'Alarm -> SNS topic library-alerts', { critical: false });
edge('node-sns', 'node-team', 'r', 'SMTP', 'event', 'Alarm email', { critical: false });
edge('node-budgets', 'node-team', 'l', 'SMTP', 'event', 'Budget alert email', { critical: false });

// ---------- edges: deployment ----------
edge('node-github', 'node-eb', 'l', 'HTTPS', 'request', 'CI/CD: OIDC role -> new version -> rolling deploy', { critical: false });
edge('node-github', 'node-s3-artifacts', 'd', 'HTTPS', 'request', 'Uploads the app bundle', { critical: false });
edge('node-eb', 'node-asg', 'l', 'HTTPS', 'dependency', 'Elastic Beanstalk manages the Auto Scaling group (and the ALB)', { critical: false });

// ---------- edges: route tables and logging (so nothing is left unconnected) ----------
edge('node-rt-public', 'node-igw', 'u', 'TCP', 'dependency', 'Public route table: 0.0.0.0/0 -> Internet Gateway (public-a, public-b)', { critical: false });
edge('node-rds-a', 'node-rt-db', 'd', 'TCP', 'dependency', 'The DB subnets use library-db-rt: local routes only, no internet', { critical: false });
edge('node-alb', 'node-s3-logs', 'u', 'HTTPS', 'telemetry', 'ALB access logs -> S3 (Glacier after 30 days)', { critical: false });
edge('node-iam', 'node-github', 'l', 'HTTPS', 'dependency', 'OIDC role github-actions-library-deploy: GitHub signs in without stored AWS keys', { critical: false });

// ---------- draft ----------
const draft = {
  format: 'aws-architecture-lab',
  version: 2,
  applicationRelease: {
    version: '1.0.0',
    buildId: '75e56feb-53b8-4fda-917d-db7fdac86133',
    channel: 'preview',
    builtAt: '2026-10-02T03:59:33.000Z',
    draftVersion: 2,
  },
  savedAt: new Date().toISOString(),
  state: {
    draftName: 'CST-Library-Reservation-System-Final',
    nodes,
    edges,
    scenario: {
      id: 'reserve-book',
      name: 'Reserve a book',
      method: 'POST',
      path: '/api/reservations',
      startNodeId: 'node-user',
      trafficLevel: 'normal',
    },
    simulationResult: null,
    activeFailures: [],
    activeLabReference: null,
    activeChallengeId: null,
    challengeResult: null,
    appMode: 'design',
    selectedNodeId: null,
    selectedEdgeId: null,
    activeStepIndex: null,
    playbackSpeed: 1,
    highlightTaskFlow: true,
    showNaclSideColumn: false,
    viewport: { x: 230, y: 150, zoom: 0.33 },
  },
};

writeFileSync(out, JSON.stringify(draft, null, 2) + '\n');
console.log(`wrote ${out}: ${nodes.length} nodes, ${edges.length} edges`);
