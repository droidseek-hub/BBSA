enum ComplaintStatus { baru, siasatan, menunggu, selesai }

typedef ComplaintSubmission = ({String id, String ticket, String uploadCode});

const complaintFileLimit = 3 * 1024 * 1024;

class Complaint {
  Complaint.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String?,
      ticket = row['ticket'] as String,
      title = row['title'] as String,
      status = ComplaintStatus.values.byName(row['status'] as String),
      createdAt = DateTime.parse(row['created_at'] as String),
      sender = row['sender_name'] as String?,
      phone = row['sender_phone'] as String?,
      club = (row['club'] as Map?)?['name'] as String?,
      fromClub = row['from_club'] == true,
      body = row['body'] as String?,
      files = ((row['complaint_files'] ?? row['files']) as List? ?? [])
          .cast<Map<String, dynamic>>()
          .map(ComplaintFile.fromJson)
          .toList(),
      replies =
          ((row['complaint_replies'] ?? row['replies']) as List? ?? [])
              .cast<Map<String, dynamic>>()
              .map(ComplaintReply.fromJson)
              .toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  final String? id, sender, phone, club, body;
  final String ticket, title;
  final ComplaintStatus status;
  final DateTime createdAt;
  final bool fromClub;
  final List<ComplaintFile> files;
  final List<ComplaintReply> replies;
}

class ComplaintFile {
  ComplaintFile.fromJson(Map<String, dynamic> row)
    : path = row['path'] as String,
      name = row['name'] as String,
      size = row['size'] as int?;

  final String path, name;
  final int? size;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

class ComplaintReply {
  ComplaintReply.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String?,
      authorId = row['author_member_id'] as String?,
      body = row['body'] as String,
      createdAt = DateTime.parse(row['created_at'] as String);

  final String? id, authorId;
  final String body;
  final DateTime createdAt;
}

typedef OfficerComplaints = ({List<Complaint> complaints, String? memberId});
