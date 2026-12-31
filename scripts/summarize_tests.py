import glob
import os
import sys
import xml.etree.ElementTree as ET

def parse_test_suite_element(test_suite):
    return {
        'name': test_suite.get('name'),
        'tests': int(test_suite.get('tests', 0)),
        'failures': int(test_suite.get('failures', 0)),
        'errors': int(test_suite.get('errors', 0)),
        'skipped': int(test_suite.get('skipped', 0)),
        'time': float(test_suite.get('time', 0))
    }

def summarize_test_reports():
    report_files = glob.glob('target/surefire-reports/TEST-*.xml') + glob.glob('target/failsafe-reports/TEST-*.xml')
    if not report_files:
        print("No test reports found.")
        sys.exit(0)

    total = {'tests': 0, 'failures': 0, 'errors': 0, 'skipped': 0, 'time': 0}
    results = []

    for file in report_files:
        try:
            tree = ET.parse(file)
            root = tree.getroot()
            suites = [root] if root.tag == 'testsuite' else root.findall('testsuite')
            for testsuite in suites:
                data = parse_test_suite_element(testsuite)
                results.append(data)
                total['tests'] += data['tests']
                total['failures'] += data['failures']
                total['errors'] += data['errors']
                total['skipped'] += data['skipped']
                total['time'] += data['time']
        except (ET.ParseError, ValueError, OSError):
            print(f"could not parse {file}", file=sys.stderr)

    print("| Test class | Tests | Failures | Errors | Skipped | Time (s) |")
    print("| --- | --- | --- | --- | --- | --- |")
    for data in sorted(results, key=lambda x: x['name']):
        print(f"| {data['name']} | {data['tests']} | {data['failures']} | {data['errors']} | {data['skipped']} | {data['time']:.2f} |")
    print(f"| **Total** | {total['tests']} | {total['failures']} | {total['errors']} | {total['skipped']} | {total['time']:.2f} |")

def main():
    summarize_test_reports()

if __name__ == "__main__":
    main()
