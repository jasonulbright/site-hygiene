# Checks

This page lists every check of a scan.

## What it does

A check is a function over the data that the scan read. A check that finds a problem adds a finding with the check ID, the category, the severity, the object, the evidence and the recommendation. The summary lists the same checks with their counts.

## When to use it

Use it to learn what a check ID means and which severity it has.

## Requirements

None.

## Fixes

Check SUP-01 has a repair window, **Fix Supersedence**. See [Findings](../core/findings.md). The checks SUP-02 and SUP-03 have guidance only: a loop and a disabled superseding application need a decision that the tool cannot make for you.

The rule behind the next checks: no active application depends on or supersedes a retired application, and no task sequence installs a retired or superseded application. SUP-04 and DEP-04 (the target is retired) and APP-07 (the retired application holds rules itself) have fixes that use the supported cmdlets `Set-CMApplicationSupersedence -RemoveSupersedence` and `Remove-CMDeploymentTypeDependency`; each fix then deletes the old revisions that its change makes. APP-08 qualifies a superseded application for deletion only when no deployment, dependency, task sequence or stale reference row refers to it; a retired superseded application is left to SUP-04, and once its rule is gone APP-01 reports it. TSQ-05 and TSQ-06 report only: a task sequence is never edited from here.

PKG-02 and TSQ-07 find a package with programs and a task sequence that nothing uses. Nothing deploys the object, and no task sequence refers to it. For a package, no program of another package runs one of its programs first. Each check gives an object a grace window of 30 days from its last change. An object with no change date is not reported. A task sequence that the account cannot see (outside its security scope, or deleted) still counts as use of an object it names, so such an object is not reported. PKG-02 reads the programs that the account can read. A program that the account cannot read, and that runs a program of this package first, is not seen, so scan with an account that can read every package before you run the fix. The fixes delete the object. TSQ-07 cannot see stand-alone media or prestaged media. Before you delete a task sequence, make sure that no media uses it.

PKG-03 finds a program that runs another program first, when a program in that chain is missing, the site deletes it, it is disabled, or the chain is a loop. A program that the account cannot read shows as missing. PKG-03 has guidance only: you select the correct program in the console.

## Optional Checks

DPT-03 and DPT-04 depend on your network and on your traffic shaping tools. A scan does not run them until you select their areas in **Options > Scan**: **Distribution Point LEDBAT (Optional)** and **Distribution Point Content Validation (Optional)**. They have the severity **Info**. The tool does not add them to the saved scan that marks new findings.

DPT-03 reports each Windows distribution point with the setting **Adjust the download speed to use the unused network bandwidth (Windows LEDBAT)** off. The fix turns the setting on with `Set-CMDistributionPoint -EnableLedbat $true`. To turn it off again, run the same command with `$false`. LEDBAT needs Windows Server 2016 with current updates, or later. See [Install and configure distribution points](https://learn.microsoft.com/intune/configmgr/core/servers/deploy/configure/install-and-configure-distribution-points#configure-a-distribution-point).

DPT-04 lists each Windows distribution point that has content, and states whether its content validation schedule is on. The fix asks the site to validate each content item of that server, with the [VerifyPackage](https://learn.microsoft.com/intune/configmgr/develop/reference/core/servers/configure/verifypackage-method-in-class-sms_distributionpoint) method. The distribution point reads every file, which loads its disk and processor. The results show in **Monitoring > Distribution Status > Content Status**. A content item with a missing or changed file then shows as failed. Redistribute that content to repair it.

## Software Update Point Services

UPD-06 reads the services **WSUS Service**, **World Wide Web Publishing Service** and, for a Windows Internal Database, **Windows Internal Database** on each software update point server. The read needs local administrator rights on that server and WinRM. A server that the tool cannot read shows as a skipped check. The fix starts the stopped services. A finding has no fix when a stopped service is disabled or a required service is not installed. When the tool cannot read a server, the saved scan keeps its last UPD-06 finding. After the fix, check `WSUSCtrl.log` and `WCM.log`. See [Troubleshoot software update synchronization](https://learn.microsoft.com/troubleshoot/mem/configmgr/update-management/troubleshoot-software-update-synchronization#verify-prerequisites).

## Checks

| ID | Category | Severity | Title |
|---|---|---|---|
| APP-01 | Applications | Warning | Application with No Deployments or References |
| APP-02 | Applications | Error | Retired Application Still Deployed |
| APP-03 | Applications | Warning | Superseded Application Still Deployed |
| APP-04 | Applications | Warning | Deployment Type Content Source Missing or Unreachable |
| APP-05 | Applications | Info | Application with Old Revisions |
| APP-07 | Applications | Warning | Retired Application That Still Supersedes or Depends on an Application |
| APP-08 | Applications | Info | Superseded Application That Qualifies for Deletion |
| PKG-01 | Packages | Warning | Package with No Programs and No References |
| PKG-02 | Packages | Warning | Package with Programs That Nothing Deploys or References |
| PKG-03 | Packages | Error | Program with a Broken Run-Another-Program-First Chain |
| CNT-01 | Content | Warning | Content Failed on One or More Distribution Points |
| CNT-02 | Content | Info | Content Distribution in Progress Beyond Threshold |
| CNT-03 | Content | Error | Deployed Content on No Distribution Point |
| SUP-01 | Relationships | Error | Supersedence Referencing a Deleted Application |
| SUP-02 | Relationships | Error | Circular Supersedence Chain |
| SUP-03 | Relationships | Warning | Superseding Application Disabled |
| SUP-04 | Relationships | Warning | Supersedence Target Retired or Expired |
| DEP-01 | Relationships | Error | Dependency Referencing a Deleted Application |
| DEP-02 | Relationships | Error | Circular Dependency |
| DEP-03 | Relationships | Warning | Dependency Target Disabled |
| DEP-04 | Relationships | Warning | Dependency Target Retired or Expired |
| DEP-05 | Relationships | Info | Dependency Target Reports No Packaged Content |
| REL-01 | Relationships | Info | Application Relationships Without Manufacturer Metadata |
| DEV-01 | Devices | Warning | Inactive Devices Beyond Threshold |
| DEV-02 | Devices | Warning | Duplicate Device Records |
| DEV-03 | Devices | Info | Clients Below the Newest Client Version |
| BND-01 | Boundaries | Warning | Boundary in No Boundary Group |
| BND-02 | Boundaries | Warning | Boundary Group with No Site Systems |
| BND-03 | Boundaries | Info | Overlapping IP-Range Boundaries |
| TSQ-01 | Task Sequences | Error | Task Sequence Referencing Deleted Content |
| TSQ-02 | Task Sequences | Warning | Boot Image or Driver Package Referenced by Nothing |
| TSQ-03 | Task Sequences | Warning | Application in a Task Sequence Without the Task Sequence Install Setting |
| TSQ-04 | Task Sequences | Error | Application in a Task Sequence with Content on No Distribution Point |
| TSQ-05 | Task Sequences | Warning | Task Sequence Installs a Retired or Superseded Application |
| TSQ-06 | Task Sequences | Warning | Stale Reference Rows of a Task Sequence That the Site Does Not Return |
| TSQ-07 | Task Sequences | Warning | Task Sequence That Nothing Deploys or References |
| UPD-01 | Updates | Warning | Software Update Group with a High Expired-Update Ratio |
| UPD-03 | Updates | Warning | Automatic Deployment Rule Disabled, Stale, or Erroring |
| UPD-06 | Updates | Error | Stopped Software Update Point Service |
| MNT-01 | Site | Info | Recommended Maintenance Tasks Disabled |
| MNT-02 | Site | Warning | Site Backup Task Disabled |
| COL-01 | Collections | Info | Empty Collection Nothing References |
| COL-02 | Collections | Warning | Deployment Targeting an Empty Collection |
| COL-03 | Collections | Warning | Incremental-Evaluation Collection Count Over Ceiling |
| COL-04 | Collections | Warning | Collection Evaluation Run Time Over Threshold |
| COL-05 | Collections | Warning | Sub-Daily Full Evaluation on an Incremental Collection |
| COL-06 | Collections | Info | Scheduled Evaluation on a Direct-Rule-Only Collection |
| COL-07 | Collections | Warning | Include/Exclude Reference Chain Over Depth Threshold |
| COL-08 | Collections | Error | Circular Collection Reference |
| COL-09 | Collections | Info | Full-Update Start-Time Hot Spot |
| DPL-01 | Deployments | Info | Deployment Past Its Expiration Time |
| DPL-02 | Deployments | Error | Required Deployment Past Deadline with High Failures |
| COL-10 | Collections | Info | Expired One-Time Maintenance Window |
| DPL-03 | Deployments | Info | Available Deployment with No Takers |
| DPL-04 | Deployments | Warning | Required Deployment to a Built-In All-Resources Collection |
| DPL-05 | Deployments | Warning | Deployment of a Disabled Task Sequence or Program |
| DPL-06 | Deployments | Info | Deployment Created More Than the Age Threshold Ago |
| UPD-04 | Updates | Warning | Software Update Group Over the Per-Deployment Update Limit |
| UPD-05 | Updates | Info | Deployment Package Holding Expired Update Content |
| DPT-01 | Distribution Points | Warning | Distribution Point in No Boundary Group |
| DPT-02 | Distribution Points | Info | Distribution Point Group with No Members |
| DPT-03 | Distribution Points | Info | Distribution Point Without Windows LEDBAT |
| DPT-04 | Distribution Points | Info | Distribution Point Content Validation on Demand |
| CFG-01 | Compliance | Info | Configuration Baseline Deployed Nowhere |
| CFG-02 | Compliance | Info | Configuration Item in No Baseline |
| CFG-03 | Compliance | Info | Custom Client Settings Deployed to No Collection |
| DRV-01 | Drivers | Info | Driver in No Driver Package or Boot Image |
| SEC-01 | Security | Warning | Administrative User with a Deleted Directory Account |

Severity is **Error**, **Warning** or **Info**.

## Steps

1. Open [Summary](../core/summary.md) to see the count of each check.
2. Open [Findings](../core/findings.md) to see the findings of a check.

## Limits

- A scan reads only the areas of **Options > Scan**. A check whose data is not read finds nothing.
- Some checks have guidance only. They have no fix script.
- UPD-03 shows the error code of a rule as hexadecimal, with the text of the code when it is known.

## Troubleshooting

None.

## Links

- [Findings](../core/findings.md)
- [Summary](../core/summary.md)
